import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hansard_mobile/core/auth/auth_controller.dart';
import 'package:hansard_mobile/core/auth/user_profile.dart';
import 'package:hansard_mobile/core/errors/api_failure.dart';
import 'package:hansard_mobile/core/routing/app_router.dart';
import 'package:hansard_mobile/features/editorial/compilation_screens.dart';
import 'package:hansard_mobile/features/editorial/editorial_controller.dart';
import 'package:hansard_mobile/features/operations/domain.dart';
import 'package:hansard_mobile/features/operations/operations.dart';

import 'support/fakes.dart';

class EditorialMemoryRecovery implements RecoveryStore {
  Json value = {};
  @override
  Future<Json> read() async => detached(value);
  @override
  Future<void> write(Json data) async {
    value = detached(data);
  }
}

const docId = 'aa4c335a-9b14-445a-9711-057bc77608ee';
const blockId = 'bb4c335a-9b14-445a-9711-057bc77608ee';
const revisionId = 'cc4c335a-9b14-445a-9711-057bc77608ee';
const sourceId = 'dd4c335a-9b14-445a-9711-057bc77608ee';
const sourcePath = '$workingRoot$docId/';

class EditorFixture {
  int revision = 1;
  bool frozen = false;
  List<Json> blocks = [
    {
      'id': blockId,
      'text': 'Original speech 😀.',
      'block_type': 'speech',
      'working_speaker': null,
      'start_offset_ms': null,
      'end_offset_ms': null,
    },
  ];
  final List<Json> mutations = [];
  final List<String> paths = [];
  FutureOr<ResponseBody> Function(RequestOptions)? intercept;
  late final api = fakeApi(
    store: MemorySessionStore(testPair),
    handler: handle,
  );
  final recovery = EditorialMemoryRecovery();
  late final op = Operations(
    api,
    () => WorkspaceAccess.fromJson(bootstrapJson()),
    recovery: recovery,
  );
  late final editor = EditorialController(
    op,
    docId,
    debounce: const Duration(days: 1),
  );
  Future<ResponseBody> handle(RequestOptions request) async {
    paths.add(request.path);
    if (intercept != null) return await intercept!(request);
    return normal(request);
  }

  ResponseBody normal(RequestOptions request) {
    if (request.method == 'POST') {
      final body = detached(object(request.data));
      mutations.add(body);
      for (final operation in objects(body['operations'])) {
        if (operation['type'] == 'update_block') {
          final index = blocks.indexWhere(
            (b) => b['id'] == operation['block_id'],
          );
          blocks[index] = {...blocks[index], ...object(operation['changes'])};
        }
      }
      revision++;
      return jsonResponse({
        'current_revision': revision,
        'operation': {'resulting_revision': revision},
      });
    }
    if (request.path == sourcePath) {
      return jsonResponse({
        'id': docId,
        'recording': sourceId,
        'title': 'Synthetic working transcript',
        'status': frozen ? 'ready' : 'draft',
        'revision_number': revision,
        'permitted_actions': frozen
            ? ['read']
            : ['read', 'edit', 'undo', 'redo'],
      });
    }
    if (request.path == '${sourcePath}blocks/') {
      return jsonResponse({
        'count': blocks.length,
        'next': null,
        'results': blocks,
      });
    }
    return jsonResponse({'count': 0, 'next': null, 'results': []});
  }

  Future<void> initialize() async {
    await api.tokens.restore();
    await editor.load();
  }

  void dispose() {
    if (!editor.closed) editor.dispose();
    if (!op.closed) op.dispose();
    api.dispose();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'forbidden editing preserves a draft when document read access remains',
    () async {
      final f = EditorFixture();
      addTearDown(f.dispose);
      await f.initialize();
      f.editor.editText(blockId, 'Unsaved human correction');
      f.intercept = (o) => o.method == 'POST' ? rejected(403) : f.normal(o);
      expect(await f.editor.save(), isFalse);
      expect(f.editor.revoked, isFalse);
      expect(f.editor.drafts[blockId], 'Unsaved human correction');
      expect(f.editor.pending, isNotNull);
      expect(f.editor.state, SaveState.failed);
    },
  );
  test(
    'denied workflow action cannot discard another readable editor draft',
    () async {
      final f = EditorFixture();
      addTearDown(f.dispose);
      await f.initialize();
      f.editor.editText(blockId, 'Retain this separate draft');
      f.intercept = (o) => o.method == 'POST' ? rejected(403) : f.normal(o);
      await expectLater(
        f.op.mutate('editorial/other-action/', {}),
        throwsA(isA<ApiFailure>()),
      );
      expect(f.editor.revoked, isFalse);
      expect(f.editor.drafts[blockId], 'Retain this separate draft');
    },
  );
  test(
    'denied action with confirmed read revocation clears sensitive drafts',
    () async {
      final f = EditorFixture();
      addTearDown(f.dispose);
      await f.initialize();
      f.editor.editText(blockId, 'Private draft');
      f.intercept = (_) => rejected(403);
      expect(await f.editor.save(), isFalse);
      expect(f.editor.revoked, isTrue);
      expect(f.editor.drafts, isEmpty);
      expect(f.editor.blocks, isEmpty);
      expect(f.editor.pending, isNull);
      expect(f.editor.document, isNull);
    },
  );
  test('replay newer than its original resulting revision cannot overwrite later text', () async {
    final f = EditorFixture();
    addTearDown(f.dispose);
    await f.initialize();
    var interrupted = true;
    f.intercept = (o) {
      if (o.method == 'POST') {
        if (interrupted) {
          interrupted = false;
          f.normal(o);
          return disconnected(o);
        }
        return jsonResponse({
          'current_revision': 3,
          'replayed': true,
          'operation': {'resulting_revision': 2},
        });
      }
      return f.normal(o);
    };
    f.editor.editText(blockId, 'First correction');
    expect(await f.editor.save(), false);
    f.editor.editText(blockId, 'New local continuation');
    f.blocks[0]['text'] = 'A later server correction';
    f.revision = 3;
    expect(await f.editor.retry(), false);
    expect(f.editor.state, SaveState.conflict);
    expect(f.editor.drafts[blockId], 'New local continuation');
    expect(f.editor.serverBlocks.single['text'], 'A later server correction');
    expect(f.mutations.length, 1);
  });

  test('failed follow-up refresh does not turn an acknowledged save into uncertain mutation', () async {
    final f = EditorFixture();
    addTearDown(f.dispose);
    await f.initialize();
    var confirmed = false;
    f.intercept = (o) {
      if (o.method == 'POST') {
        confirmed = true;
        return f.normal(o);
      }
      if (confirmed) return disconnected(o);
      return f.normal(o);
    };
    f.editor.editText(blockId, 'Confirmed on server');
    expect(await f.editor.save(), true);
    expect(f.editor.state, SaveState.saved);
    expect(f.editor.pending, null);
    expect(f.editor.drafts, isEmpty);
    expect(f.editor.failure, isNotNull);
    expect(f.mutations.length, 1);
  });
  group('Unicode anchors', () {
    test('supplementary characters convert both ways without rounding', () {
      const text = 'A😀B𐐷C';
      expect(
        [
          for (final n in [0, 1, 3, 4, 6, 7]) codePointOffset(text, n),
        ],
        [0, 1, 2, 3, 4, 5],
      );
      expect(
        [for (var n = 0; n <= 5; n++) utf16Offset(text, n)],
        [0, 1, 3, 4, 6, 7],
      );
      expect(codePointSlice(text, 1, 4), '😀B𐐷');
      expect(() => codePointOffset(text, 2), throwsArgumentError);
      expect(() => codePointOffset(text, 5), throwsArgumentError);
    });
    test('combining marks count as separate backend code points', () {
      const text = 'e\u0301 🇰🇪';
      expect(codePointOffset(text, 2), 2);
      expect(codePointSlice(text, 0, 2), 'e\u0301');
      expect(utf16Offset(text, 5), text.length);
      expect(() => utf16Offset(text, 6), throwsRangeError);
      expect(() => codePointOffset(text, -1), throwsRangeError);
    });
    test('empty strings and end-exclusive anchors are valid', () {
      expect(codePointOffset('', 0), 0);
      expect(utf16Offset('', 0), 0);
      expect(codePointSlice('😀', 1, 1), '');
    });
  });

  test(
    'autosave confirms backend revision and touches only mutable UUID blocks',
    () async {
      final f = EditorFixture();
      addTearDown(f.dispose);
      await f.initialize();
      f.editor.editText(blockId, 'Human correction.');
      expect(f.editor.state, SaveState.unsaved);
      expect(await f.editor.save(), true);
      expect(f.editor.state, SaveState.saved);
      expect(f.editor.revision, 2);
      expect(f.mutations.single['expected_revision'], 1);
      expect(
        f.mutations.single['client_operation_id'],
        matches(RegExp(r'^[a-f0-9-]{36}$')),
      );
      expect(f.mutations.single['operations'], [
        {
          'type': 'update_block',
          'block_id': blockId,
          'changes': {'text': 'Human correction.'},
        },
      ]);
      expect(f.paths.where((p) => p.startsWith('transcripts/')), isEmpty);
      expect(f.recovery.value, isEmpty); // no persistent editor drafts
    },
  );

  test(
    'pending autosaves serialize and preserve text typed during a save',
    () async {
      final f = EditorFixture();
      addTearDown(f.dispose);
      await f.initialize();
      final entered = Completer<void>(), release = Completer<void>();
      var posts = 0;
      f.intercept = (o) async {
        if (o.method == 'POST' && ++posts == 1) {
          entered.complete();
          await release.future;
        }
        return f.normal(o);
      };
      f.editor.editText(blockId, 'First');
      final save = f.editor.save();
      await entered.future;
      f.editor.editText(blockId, 'Second');
      final duplicate = f.editor.save();
      expect(posts, 1);
      expect(f.editor.state, SaveState.saving);
      release.complete();
      expect(await save, true);
      await duplicate;
      expect(f.editor.drafts[blockId], 'Second');
      expect(await f.editor.flush(), true);
      expect(f.mutations.map((b) => b['expected_revision']), [1, 2]);
      expect(
        f.mutations[0]['client_operation_id'],
        isNot(f.mutations[1]['client_operation_id']),
      );
      expect(f.blocks.single['text'], 'Second');
    },
  );

  test(
    'lost successful response retains exact UUID, revision and payload',
    () async {
      final f = EditorFixture();
      addTearDown(f.dispose);
      await f.initialize();
      var lost = true;
      final attempts = <Json>[];
      f.intercept = (o) {
        if (o.method == 'POST') {
          attempts.add(detached(object(o.data)));
          if (lost) {
            lost = false;
            f.normal(o);
            return disconnected(o);
          }
          return jsonResponse({
            'current_revision': f.revision,
            'replayed': true,
          });
        }
        return f.normal(o);
      };
      f.editor.editText(blockId, 'Persisted, response lost');
      expect(await f.editor.save(), false);
      expect(f.editor.state, SaveState.interrupted);
      expect(f.editor.dirty, true);
      expect(await f.editor.save(), false); // never retries automatically
      expect(attempts.length, 1);
      expect(await f.editor.retry(), true);
      expect(attempts[0], attempts[1]);
      expect(f.revision, 2);
      expect(f.editor.dirty, false);
    },
  );

  test(
    'HTTP 409 preserves drafts and requires explicit per-block reconciliation',
    () async {
      final f = EditorFixture();
      addTearDown(f.dispose);
      await f.initialize();
      f.editor.editText(blockId, 'My text');
      f.revision = 2;
      f.blocks[0]['text'] = 'Other reporter session';
      var conflict = true;
      f.intercept = (o) {
        if (o.method == 'POST' && conflict) {
          conflict = false;
          return jsonResponse({
            'error': {
              'code': 'revision_conflict',
              'details': {'current_revision': 2},
            },
          }, 409);
        }
        return f.normal(o);
      };
      expect(await f.editor.save(), false);
      final originalKey = f.editor.pending!.body['client_operation_id'];
      expect(f.editor.state, SaveState.conflict);
      expect(f.editor.drafts[blockId], 'My text');
      f.editor.editText(blockId, 'My newer text');
      expect(f.editor.state, SaveState.conflict);
      expect(await f.editor.save(), false);
      expect(f.editor.reconcile({}), false);
      expect(f.editor.reconcile({blockId: true}), true);
      expect(await f.editor.flush(), true);
      expect(f.mutations.single['expected_revision'], 2);
      expect(f.mutations.single['client_operation_id'], isNot(originalKey));
      expect(f.blocks.single['text'], 'My newer text');
    },
  );

  test(
    'choosing server text discards only the explicitly selected local change',
    () async {
      final f = EditorFixture();
      addTearDown(f.dispose);
      await f.initialize();
      f.editor.editText(blockId, 'Local');
      f.revision = 3;
      f.blocks[0]['text'] = 'Server';
      f.editor.state = SaveState.conflict;
      await f.editor.inspectConflict();
      expect(f.editor.reconcile({blockId: false}), true);
      expect(f.editor.textFor(f.editor.blocks.single), 'Server');
      expect(f.editor.drafts, isEmpty);
      expect(f.mutations, isEmpty);
    },
  );

  test(
    'deleted server blocks cannot be resurrected by reapplying text',
    () async {
      final f = EditorFixture();
      addTearDown(f.dispose);
      await f.initialize();
      f.editor.editText(blockId, 'Keep');
      f.blocks = [];
      f.revision = 2;
      f.editor.state = SaveState.conflict;
      await f.editor.inspectConflict();
      expect(f.editor.reconcile({blockId: true}), false);
      expect(f.editor.reconcile({blockId: false}), true);
    },
  );

  test(
    'page refresh cannot silently advance revision under pending edits',
    () async {
      final f = EditorFixture();
      addTearDown(f.dispose);
      await f.initialize();
      f.editor.editText(blockId, 'Local');
      f.revision = 2;
      await f.editor.load();
      expect(f.editor.state, SaveState.conflict);
      expect(f.editor.drafts[blockId], 'Local');
      expect(f.mutations, isEmpty);
    },
  );

  test('atomic batches remain bounded to fifty operations', () async {
    final f = EditorFixture();
    addTearDown(f.dispose);
    f.blocks = [
      for (var i = 0; i < 101; i++)
        {'id': 'block-$i', 'text': 'Before', 'block_type': 'speech'},
    ];
    await f.initialize();
    for (final block in f.blocks) {
      f.editor.editText(block['id'] as String, 'After');
    }
    expect(await f.editor.flush(), true);
    expect(f.mutations.map((b) => (b['operations'] as List).length), [
      50,
      50,
      1,
    ]);
    expect(f.mutations.map((b) => b['expected_revision']), [1, 2, 3]);
  });

  test('server validation keeps edits and requires explicit release before correction', () async {
    final f = EditorFixture();
    addTearDown(f.dispose);
    await f.initialize();
    var bad = true;
    f.intercept = (o) => o.method == 'POST' && bad
        ? jsonResponse({
            'error': {
              'code': 'validation_error',
              'details': {
                'text': ['Invalid input'],
              },
            },
          }, 400)
        : f.normal(o);
    f.editor.editText(blockId, 'Bad');
    expect(await f.editor.save(), false);
    final key = f.editor.pending!.body['client_operation_id'];
    expect(f.editor.drafts[blockId], 'Bad');
    f.editor.releaseRejectedAttempt();
    bad = false;
    f.editor.editText(blockId, 'Correct');
    expect(await f.editor.save(), true);
    expect(f.mutations.single['client_operation_id'], isNot(key));
  });

  test(
    'submission freeze prevents text, operations, undo and suggestion changes',
    () async {
      final f = EditorFixture();
      addTearDown(f.dispose);
      f.frozen = true;
      await f.initialize();
      f.editor.editText(blockId, 'Forbidden');
      expect(f.editor.drafts, isEmpty);
      expect(f.editor.state, SaveState.readOnly);
      expect(
        await f.editor.operation([
          {'type': 'verify_block', 'block_id': blockId, 'verified': true},
        ]),
        false,
      );
      expect(await f.editor.operation([], path: '${sourcePath}undo/'), false);
      expect(f.mutations, isEmpty);
    },
  );

  test('speaker and split operations preserve UUID attribution and explicit timing', () async {
    final f = EditorFixture();
    addTearDown(f.dispose);
    await f.initialize();
    final ops = <Json>[
      {
        'type': 'create_speaker',
        'speaker_id': sourceId,
        'changes': {
          'display_name': 'Human-confirmed witness',
          'human_confirmed': true,
        },
      },
      {
        'type': 'bulk_assign_speaker',
        'block_ids': [blockId],
        'working_speaker_id': sourceId,
      },
      {
        'type': 'split_block',
        'block_id': blockId,
        'split_index': codePointOffset('A😀B', 3),
        'split_offset_ms': 1520,
        'new_block_id': revisionId,
      },
    ];
    expect(await f.editor.operation(ops), true);
    expect(f.mutations.single['operations'], ops);
    expect(f.mutations.single.containsKey('expected_version'), false);
  });

  test('undo uses current server revision and returned revision rather than local decrement', () async {
    final f = EditorFixture();
    addTearDown(f.dispose);
    await f.initialize();
    f.editor.editText(blockId, 'Edit');
    await f.editor.flush();
    expect(await f.editor.operation([], path: '${sourcePath}undo/'), true);
    expect(f.editor.revision, 3);
    expect(f.mutations.last['expected_revision'], 2);
    expect(f.mutations.last.containsKey('operations'), false);
  });

  test(
    'authorized session cleanup removes drafts, source and uncertain attempts',
    () async {
      final f = EditorFixture();
      addTearDown(f.dispose);
      await f.initialize();
      f.editor.editText(blockId, 'Confidential');
      for (final callback in f.op.accessLost.toList()) {
        callback();
      }
      expect(f.editor.revoked, true);
      expect(f.editor.blocks, isEmpty);
      expect(f.editor.drafts, isEmpty);
      expect(f.editor.originals, isEmpty);
      expect(f.editor.document, null);
      expect(f.editor.pending, null);
      expect(await f.editor.save(), false);
    },
  );

  test('late successful saves cannot restore content after logout', () async {
    final f = EditorFixture();
    addTearDown(f.dispose);
    await f.initialize();
    final entered = Completer<void>(), release = Completer<void>();
    f.intercept = (o) async {
      if (o.method == 'POST') {
        entered.complete();
        await release.future;
      }
      return f.normal(o);
    };
    f.editor.editText(blockId, 'Confidential');
    final save = f.editor.save();
    await entered.future;
    f.op.dispose();
    release.complete();
    expect(await save, false);
    expect(f.editor.blocks, isEmpty);
    expect(f.editor.document, null);
    // Fixture teardown must not dispose Operations twice.
    f.editor.dispose();
    f.api.dispose();
  });

  test('session registry retains editors and clears workflow payloads on access loss', () async {
    final f = EditorFixture();
    await f.api.tokens.restore();
    final session = EditorialSession(f.op);
    final first = session.editor(docId);
    await first.load();
    first.editText(blockId, 'In-memory draft');
    expect(identical(session.editor(docId), first), true);
    session.workflow('action/').pending = EditorialAttempt('action/', {
      'text': 'Secret',
    });
    for (final callback in f.op.accessLost.toList()) {
      callback();
    }
    expect(first.drafts, isEmpty);
    expect(session.workflow('action/').pending, null);
    session.dispose();
    f.op.dispose();
    f.api.dispose();
  });

  test('workflow retry uses version not revision and rejects changed uncertain input', () async {
    final f = EditorFixture();
    addTearDown(f.dispose);
    await f.initialize();
    var interrupted = true;
    final bodies = <Json>[];
    f.intercept = (o) {
      if (o.method == 'POST') {
        bodies.add(detached(object(o.data)));
        if (interrupted) {
          interrupted = false;
          return disconnected(o);
        }
        return jsonResponse({'version': 8});
      }
      return f.normal(o);
    };
    final action = WorkflowMutation(),
        payload = <String, dynamic>{
          'expected_version': 7,
          'client_operation_id': sourceId,
          'summary': 'Accept after review',
        };
    await expectLater(
      action.send(f.op, 'editorial/reviews/review/accept/', payload),
      throwsA(isA<ApiFailure>()),
    );
    await expectLater(
      action.send(f.op, 'editorial/reviews/review/accept/', {
        ...payload,
        'summary': 'Changed',
      }),
      throwsA(isA<ApiFailure>()),
    );
    expect(bodies.length, 1);
    expect(
      await action.send(f.op, 'editorial/reviews/review/accept/', payload),
      {'version': 8},
    );
    expect(bodies[0], bodies[1]);
    expect(action.pending, null);
  });

  group('independent approval', () {
    Future<void> check({
      bool explicit = true,
      bool author = false,
      bool reviewer = false,
    }) async {
      final f = EditorFixture();
      addTearDown(f.dispose);
      await f.api.tokens.restore();
      final actor = f.op.access().user.id;
      f.intercept = (o) {
        if (o.path == 'bootstrap/') {
          return jsonResponse({
            'capabilities': {'approve': explicit},
          });
        }
        if (o.path == 'editorial/compiled-reports/$docId/') {
          return jsonResponse({
            'id': docId,
            'current_revision': revisionId,
            'version': 9,
            'blockers': [],
            'permitted_actions': ['request_approval_validation'],
          });
        }
        if (o.path.contains('/revisions/')) {
          return jsonResponse({
            'revision_id': revisionId,
            'checksum': List.filled(64, 'a').join(),
            'snapshot': {
              'contribution_manifest': {
                'sources': [
                  {'submission_id': sourceId},
                ],
              },
            },
          });
        }
        if (o.path == 'editorial/submissions/$sourceId/document/') {
          return jsonResponse({
            'snapshot': {
              'metadata': {
                'author_ids': author ? [actor] : ['another-author'],
              },
            },
          });
        }
        if (o.path == 'editorial/reviews/') {
          return jsonResponse({
            'count': 1,
            'next': null,
            'results': [
              {
                'status': 'accepted',
                'reviewer': reviewer ? actor : 'another-reviewer',
              },
            ],
          });
        }
        return f.normal(o);
      };
      final session = EditorialSession(f.op);
      addTearDown(session.dispose);
      if (!explicit || author || reviewer) {
        await expectLater(
          prepareApproval(session, docId),
          throwsA(isA<ApiFailure>()),
        );
      } else {
        final prepared = await prepareApproval(session, docId);
        expect(object(prepared['report'])['version'], 9);
        expect(object(prepared['document'])['revision_id'], revisionId);
        expect(
          object(prepared['document'])['checksum'],
          List.filled(64, 'a').join(),
        );
      }
      expect(f.mutations, isEmpty);
    }

    test(
      'superuser-style effective permission without explicit capability is insufficient',
      () => check(explicit: false),
    );
    test(
      'included contribution authors are prohibited',
      () => check(author: true),
    );
    test('accepting reviewers are prohibited', () => check(reviewer: true));
    test(
      'independent approver receives exact current revision and checksum',
      () => check(),
    );
  });

  test('protected editorial, submission, compiled and reviewer deep links enforce permissions', () {
    final access = WorkspaceAccess.fromJson(
      bootstrapJson(
        user: profileJson(permissions: ['editorial.view_workingtranscript']),
      ),
    );
    final state = SessionState(SessionPhase.authenticated, access: access);
    for (final path in [
      '/editorial/working/$docId',
      '/editorial/submissions/$docId',
      '/editorial/compiled/$docId',
      '/review/$docId',
    ]) {
      expect(sessionRedirect(state, Uri.parse(path)), '/access-denied');
    }
  });

  test(
    'numeric conflict details remain available without parsing a message',
    () async {
      final f = EditorFixture();
      addTearDown(f.dispose);
      await f.api.tokens.restore();
      f.intercept = (o) => jsonResponse({
        'error': {
          'code': 'revision_conflict',
          'details': {
            'current_revision': 12,
            'gaps_ms': [
              [0, 500],
            ],
          },
        },
      }, 409);
      try {
        await f.op.get('fixture/');
        fail('Expected failure');
      } on ApiFailure catch (e) {
        expect(e.details['current_revision'], 12);
        expect(e.details['gaps_ms'], [
          [0, 500],
        ]);
      }
    },
  );
}
