import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hansard_mobile/core/auth/user_profile.dart';
import 'package:hansard_mobile/core/theme/studio_theme.dart';
import 'package:hansard_mobile/features/editorial/compilation_screens.dart';
import 'package:hansard_mobile/features/editorial/editor_screen.dart';
import 'package:hansard_mobile/features/editorial/editor_panels.dart';
import 'package:hansard_mobile/features/editorial/editorial_controller.dart';
import 'package:hansard_mobile/features/editorial/editorial_workspace.dart';
import 'package:hansard_mobile/features/editorial/review_screens.dart';
import 'package:hansard_mobile/features/operations/domain.dart';
import 'package:hansard_mobile/features/operations/operations.dart';

import 'stage3_editorial_test.dart'
    show
        EditorialMemoryRecovery,
        EditorFixture,
        docId,
        blockId,
        revisionId,
        sourceId;
import 'support/fakes.dart';

Future<void> surface(
  WidgetTester tester,
  Widget child,
  Operations op, {
  Size size = const Size(390, 844),
  bool dark = false,
  EditorialSession? editorialSession,
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        operationsProvider.overrideWithValue(op),
        if (editorialSession != null)
          editorialSessionProvider.overrideWithValue(editorialSession),
      ],
      child: MaterialApp(
        theme: StudioTheme.build(Brightness.light),
        darkTheme: StudioTheme.build(Brightness.dark),
        themeMode: dark ? ThemeMode.dark : ThemeMode.light,
        home: Scaffold(body: child),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'large editor uses lazy fields, accommodates the keyboard and clears revoked text',
    (tester) async {
      final f = EditorFixture();
      f.blocks = [
        for (var i = 0; i < 2000; i++)
          {
            'id': 'stable-$i',
            'block_type': 'speech',
            'text':
                'Synthetic paragraph $i. Parliamentary speech remains private.',
          },
      ];
      await f.api.tokens.restore();
      final session = EditorialSession(f.op);
      await tester.runAsync(() => session.editor(docId).load());
      addTearDown(session.dispose);
      addTearDown(f.dispose);
      await surface(
        tester,
        const TranscriptEditorScreen(id: docId),
        f.op,
        size: const Size(390, 844),
        editorialSession: session,
      );
      expect(find.byType(TextField).evaluate().length, lessThan(15));
      await tester.tap(find.byType(TextField).first);
      tester.view.viewInsets = const FakeViewPadding(bottom: 320);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      expect(tester.takeException(), null);
      for (final callback in f.op.accessLost.toList()) {
        callback();
      }
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      expect(
        find.textContaining('Sensitive local content was cleared'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'review coordinator without review capability opens submissions rather than reviewer queue',
    (tester) async {
      final paths = <String>[];
      final user = profileJson(
        permissions: ['editorial.assign_reviewers', 'editorial.view_review'],
      );
      final api = fakeApi(
        store: MemorySessionStore(testPair),
        handler: (o) {
          paths.add(o.path);
          return jsonResponse({'count': 0, 'next': null, 'results': []});
        },
      );
      await api.tokens.restore();
      final op = Operations(
        api,
        () => WorkspaceAccess.fromJson(bootstrapJson(user: user)),
        recovery: EditorialMemoryRecovery(),
      );
      addTearDown(() {
        op.dispose();
        api.dispose();
      });
      await surface(tester, const ReviewQueueScreen(), op);
      expect(paths, ['editorial/submissions/']);
    },
  );

  for (final resolveIssue in [false, true]) {
    testWidgets(
      resolveIssue
          ? 'issue resolution requests a server-generated successor compilation'
          : 'compilation sends accepted source options with the report version',
      (tester) async {
        Json? sent;
        String? target;
        final api = fakeApi(
          store: MemorySessionStore(testPair),
          handler: (o) {
            if (o.method == 'POST') {
              target = o.path;
              sent = detached(object(o.data));
              return jsonResponse({
                'id': revisionId,
                'revision_number': 2,
                'checksum': 'server-generated',
              });
            }
            if (o.path == 'editorial/submissions/') {
              expect(o.queryParameters, {
                'proceeding': 'proceeding',
                'status': 'accepted',
              });
              return jsonResponse({
                'count': 1,
                'next': null,
                'results': [
                  {
                    'id': sourceId,
                    'submission_number': 1,
                    'status': 'accepted',
                    'submitted_by': 'reporter',
                    'working_revision_number': 8,
                  },
                ],
              });
            }
            return jsonResponse({
              'id': docId,
              'proceeding': 'proceeding',
              'version': 5,
              'status': 'draft',
              'permitted_actions': ['compile'],
            });
          },
        );
        await api.tokens.restore();
        final op = Operations(
          api,
          () => WorkspaceAccess.fromJson(bootstrapJson()),
          recovery: EditorialMemoryRecovery(),
        );
        final session = EditorialSession(op);
        addTearDown(() {
          session.dispose();
          op.dispose();
          api.dispose();
        });
        await surface(
          tester,
          Builder(
            builder: (context) => TextButton(
              onPressed: () => configureCompilation(
                context,
                session,
                {'id': docId, 'proceeding': 'proceeding'},
                issue: resolveIssue
                    ? {'id': 'gap', 'issue_type': 'coverage_gap'}
                    : null,
                initial: {
                  'contributions': [
                    {'submission': sourceId},
                  ],
                  'expected_extent': [0, 60000],
                  'scope_reason': 'Synthetic full sitting',
                  'scope_evidence': 'Clerk-checked boundaries',
                },
              ),
              child: const Text('Configure canonical compilation'),
            ),
          ),
          op,
          size: const Size(1100, 1100),
        );
        await tester.tap(find.text('Configure canonical compilation'));
        await tester.pumpAndSettle();
        if (resolveIssue) {
          final reason = find.widgetWithText(
            TextField,
            'Required issue resolution reason',
          );
          await tester.scrollUntilVisible(
            reason,
            250,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.enterText(
            reason,
            'Verified non-speech and corrected accepted-source selection.',
          );
        }
        await tester.tap(find.text('Create immutable compilation revision'));
        await tester.pumpAndSettle();
        expect(sent!['expected_version'], 5);
        expect(sent!.containsKey('expected_revision'), false);
        expect(object(sent!['options'])['contributions'], [
          {'submission': sourceId},
        ]);
        expect(object(sent!['options'])['expected_extent'], [0, 60000]);
        expect(sent!.containsKey('document_snapshot'), false);
        expect(
          target,
          resolveIssue
              ? 'editorial/compiled-reports/$docId/issues/gap/resolve/'
              : 'editorial/compiled-reports/$docId/compile/',
        );
        if (resolveIssue) expect(sent!['action'], 'resolve');
        expect(tester.takeException(), null);
      },
    );
  }

  testWidgets(
    'historical correction resolution uses comment version and successor reference',
    (tester) async {
      Json? sent;
      var reads = 0;
      final user = profileJson(
        permissions: [
          'editorial.decide_review',
          'editorial.view_reviewcomment',
        ],
      );
      final api = fakeApi(
        store: MemorySessionStore(testPair),
        handler: (o) {
          if (o.method == 'POST') {
            expect(
              o.path,
              'editorial/review-comments/historical-comment/resolve/',
            );
            sent = object(o.data);
            return jsonResponse({
              'id': 'historical-comment',
              'status': 'resolved',
              'version': 8,
            });
          }
          reads++;
          return jsonResponse({
            'count': 1,
            'next': null,
            'results': [
              {
                'id': 'historical-comment',
                'version': reads == 1 ? 3 : 7,
                'severity': 'required',
                'status': 'addressed',
                'text': 'Check the historical quotation.',
                'submitted_block_id': 'original-stable-block',
                'span_start': 1,
                'span_end': 2,
              },
            ],
          });
        },
      );
      await api.tokens.restore();
      final op = Operations(
        api,
        () => WorkspaceAccess.fromJson(bootstrapJson(user: user)),
        recovery: EditorialMemoryRecovery(),
      );
      addTearDown(() {
        op.dispose();
        api.dispose();
      });
      await surface(
        tester,
        const ReviewComments(
          review: {'id': 'old-review', 'version': 100},
          historicalSubmission: {
            'id': 'old-source',
            'submission_number': 1,
            'submitted_by': 'another-reporter',
          },
          currentSubmission: {'id': 'corrected-source', 'submission_number': 2},
          currentReviewId: 'current-independent-review',
        ),
        op,
        size: const Size(900, 1100),
      );
      await tester.tap(find.text('Confirm resolved'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Reason and evidence'),
        'Checked the immutable predecessor and the submitted successor.',
      );
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(sent!['expected_version'], 7);
      expect(sent!['correction_submission'], 'corrected-source');
      expect(sent!.containsKey('submitted_block_id'), false);
      expect(sent!.containsKey('span_start'), false);
    },
  );

  testWidgets('source author does not receive independent review decisions', (
    tester,
  ) async {
    final user = profileJson();
    final api = fakeApi(
      store: MemorySessionStore(testPair),
      handler: (o) => jsonResponse({
        'id': 'review',
        'reviewer': user['id'],
        'version': 1,
        'status': 'in_progress',
        'permitted_actions': ['start', 'return', 'accept', 'comment'],
      }),
    );
    await api.tokens.restore();
    final op = Operations(
      api,
      () => WorkspaceAccess.fromJson(bootstrapJson(user: user)),
      recovery: EditorialMemoryRecovery(),
    );
    addTearDown(() {
      op.dispose();
      api.dispose();
    });
    await surface(
      tester,
      ReviewDecisions(
        reviewId: 'review',
        submission: {'submitted_by': user['id']},
        onChanged: () {},
      ),
      op,
    );
    expect(find.text('Accept contribution'), findsNothing);
    expect(find.text('Return for correction'), findsNothing);
  });

  for (final stale in [false, true]) {
    testWidgets(
      stale ? 'invalidated suggestion cannot be accepted from a stale row' : 'suggestion acceptance checks the original Unicode span and current revision',
      (tester) async {
        final f = EditorFixture();
        await tester.runAsync(f.initialize);
        final session = EditorialSession(f.op);
        var reads = 0;
        final paths = <String>[];
        f.intercept = (o) {
          if (o.path == '$workingRoot$docId/suggestions/') {
            reads++;
            return jsonResponse({
              'count': 1,
              'next': null,
              'results': [
                {
                  'id': 'proposal',
                  'affected_block': blockId,
                  'status': stale && reads > 1 ? 'stale' : 'pending',
                  'span_start': 16,
                  'span_end': 17,
                  'original_text': '😀',
                  'proposed_replacement': '😀',
                  'category': 'punctuation',
                  'source_revision': 1,
                },
              ],
            });
          }
          if (o.method == 'POST') paths.add(o.path);
          return f.normal(o);
        };
        addTearDown(() {
          session.dispose();
          f.dispose();
        });
        await surface(
          tester,
          EditorPanel(
            kind: 'suggestions',
            editor: f.editor,
            session: session,
            selected: const {},
            onJump: (_) {},
            onClose: () {},
            onSeek: (_) {},
          ),
          f.op,
          size: const Size(900, 1100),
        );
        await tester.tap(find.text('accept'));
        await tester.pumpAndSettle();
        if (stale) {
          expect(paths, isEmpty);
        } else {
          expect(paths, ['editorial/suggestions/proposal/accept/']);
          expect(f.mutations.single['expected_revision'], 1);
        }
      },
    );
  }

  testWidgets('readiness blockers disable marking a document ready', (
    tester,
  ) async {
    final f = EditorFixture();
    await tester.runAsync(f.initialize);
    final session = EditorialSession(f.op);
    f.intercept = (o) => o.path.endsWith('readiness/')
        ? jsonResponse({
            'ready': false,
            'blockers': [
              {'code': 'unverified_content', 'count': 1},
            ],
            'warnings': [],
            'unresolved_coverage': [],
          })
        : f.normal(o);
    addTearDown(() {
      session.dispose();
      f.dispose();
    });
    await surface(
      tester,
      EditorPanel(
        kind: 'submissions',
        editor: f.editor,
        session: session,
        selected: const {},
        onJump: (_) {},
        onClose: () {},
        onSeek: (_) {},
      ),
      f.op,
      size: const Size(900, 1100),
    );
    await tester.tap(find.text('mark ready'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Confirm'))
          .onPressed,
      null,
    );
    expect(f.mutations, isEmpty);
  });

  for (final width in [390.0, 1280.0]) {
    testWidgets('editorial workspace renders and filters at width $width', (
      tester,
    ) async {
      final queries = <Json>[];
      final api = fakeApi(
        store: MemorySessionStore(testPair),
        handler: (o) {
          queries.add(object(o.queryParameters));
          return jsonResponse({
            'count': 1,
            'next': null,
            'results': [
              {
                'id': docId,
                'title': 'Questions to the Committee',
                'status': 'draft',
                'revision_number': 4,
                'updated_at': '2026-11-30T09:00:00+03:00',
              },
            ],
          });
        },
      );
      await api.tokens.restore();
      final op = Operations(
        api,
        () => WorkspaceAccess.fromJson(bootstrapJson()),
        recovery: EditorialMemoryRecovery(),
      );
      addTearDown(() {
        op.dispose();
        api.dispose();
      });
      await surface(
        tester,
        const EditorialWorkspaceScreen(),
        op,
        size: Size(width, 900),
      );
      expect(find.text('Questions to the Committee'), findsOneWidget);
      expect(queries.first['created_by'], op.access().user.id);
      await tester.enterText(find.byType(TextField).first, 'unmatched');
      await tester.pump();
      expect(find.text('Questions to the Committee'), findsNothing);
      expect(tester.takeException(), null);
    });
  }

  testWidgets(
    'compiled immutable preview keeps frozen identities and excludes notes',
    (tester) async {
      final paths = <String>[];
      final api = fakeApi(
        store: MemorySessionStore(testPair),
        handler: (o) {
          paths.add(o.path);
          return jsonResponse({
            'count': 2,
            'next': null,
            'previous': null,
            'revision_id': revisionId,
            'checksum': 'immutable-checksum',
            'snapshot': {
              'title': 'Exact compiled report',
              'speakers': [
                {
                  'id': sourceId,
                  'compiled_id': 'frozen-speaker',
                  'display_name': 'Historical designation',
                  'designation': 'Chair at capture',
                },
              ],
            },
            'results': [
              {
                'id': blockId,
                'compiled_id': 'source:$blockId',
                'block_type': 'speech',
                'text': 'Frozen submitted speech.',
                'compiled_speaker_id': 'frozen-speaker',
              },
              {
                'id': 'private-note',
                'block_type': 'editorial_note',
                'text': 'Internal confidential note',
                'publishable': false,
              },
            ],
          });
        },
      );
      await api.tokens.restore();
      final op = Operations(
        api,
        () => WorkspaceAccess.fromJson(bootstrapJson()),
        recovery: EditorialMemoryRecovery(),
      );
      addTearDown(() {
        op.dispose();
        api.dispose();
      });
      await surface(
        tester,
        const ImmutableDocument(
          path:
              'editorial/compiled-reports/report/revisions/revision/document/',
          compiled: true,
        ),
        op,
        dark: true,
      );
      expect(find.text('Frozen submitted speech.'), findsOneWidget);
      expect(find.textContaining('Historical designation'), findsOneWidget);
      expect(find.text('Internal confidential note'), findsNothing);
      expect(paths, [
        'editorial/compiled-reports/report/revisions/revision/document/',
      ]);
      expect(tester.takeException(), null);
    },
  );

  testWidgets(
    'submitted documents paginate their exact snapshot, without mutable reads',
    (tester) async {
      final paths = <String>[];
      final api = fakeApi(
        store: MemorySessionStore(testPair),
        handler: (o) {
          paths.add(o.path);
          final second = o.path.contains('page=2');
          return jsonResponse({
            'count': 2,
            'next': second
                ? null
                : 'editorial/submissions/source/document/?page=2',
            'previous': null,
            'revision_id': revisionId,
            'checksum': 'same-checksum',
            'snapshot': {
              'metadata': {'title': 'Exact source'},
              'speakers': [],
            },
            'results': [
              {
                'id': second ? 'second' : blockId,
                'block_type': 'speech',
                'text': second ? 'Second frozen page' : 'First frozen page',
              },
            ],
          });
        },
      );
      await api.tokens.restore();
      final op = Operations(
        api,
        () => WorkspaceAccess.fromJson(bootstrapJson()),
        recovery: EditorialMemoryRecovery(),
      );
      addTearDown(() {
        op.dispose();
        api.dispose();
      });
      await surface(
        tester,
        const ImmutableDocument(path: 'editorial/submissions/source/document/'),
        op,
      );
      await tester.tap(find.text('Next page'));
      await tester.pumpAndSettle();
      expect(find.text('Second frozen page'), findsOneWidget);
      expect(
        paths.every((p) => p.contains('submissions/source/document/')),
        true,
      );
    },
  );

  testWidgets(
    'text-span review comment sends code-point anchors and the Review version',
    (tester) async {
      Json? sent;
      final api = fakeApi(
        store: MemorySessionStore(testPair),
        handler: (o) {
          if (o.method == 'POST') {
            sent = detached(object(o.data));
            return jsonResponse({'id': 'comment', 'version': 1});
          }
          return jsonResponse({
            'id': 'review',
            'reviewer': profileJson()['id'],
            'version': 13,
            'status': 'in_progress',
            'permitted_actions': ['comment'],
          });
        },
      );
      await api.tokens.restore();
      final op = Operations(
        api,
        () => WorkspaceAccess.fromJson(bootstrapJson()),
        recovery: EditorialMemoryRecovery(),
      );
      final session = EditorialSession(op);
      addTearDown(() {
        session.dispose();
        op.dispose();
        api.dispose();
      });
      await surface(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () => createComment(
              context,
              session,
              'review',
              block: {'id': blockId, 'text': 'A😀e\u0301B'},
              selection: const TextSelection(baseOffset: 1, extentOffset: 3),
            ),
            child: const Text('Anchor comment'),
          ),
        ),
        op,
        size: const Size(900, 1100),
      );
      await tester.tap(find.text('Anchor comment'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Comment'),
        'Check this quoted symbol against source evidence.',
      );
      await tester.tap(find.text('Post comment'));
      await tester.pumpAndSettle();
      expect(sent!['expected_version'], 13);
      expect(sent!.containsKey('expected_revision'), false);
      expect(object(sent!['values'])['submitted_block_id'], blockId);
      expect(object(sent!['values'])['span_start'], 1);
      expect(object(sent!['values'])['span_end'], 2);
      expect(object(sent!['values'])['text'], contains('source evidence'));
      expect(tester.takeException(), null);
    },
  );

  testWidgets(
    'final approval sends exact immutable revision checksum and fresh report version',
    (tester) async {
      Json? sent;
      final checksum = List.filled(64, 'b').join();
      final api = fakeApi(
        store: MemorySessionStore(testPair),
        handler: (o) {
          if (o.method == 'POST') {
            sent = detached(object(o.data));
            return jsonResponse({
              'id': 'approval',
              'revision_checksum': checksum,
            });
          }
          if (o.path == 'bootstrap/') {
            return jsonResponse({
              'capabilities': {'approve': true},
            });
          }
          if (o.path.endsWith('/document/')) {
            return jsonResponse({
              'revision_id': revisionId,
              'checksum': checksum,
              'snapshot': {
                'contribution_manifest': {'sources': []},
                'expected_coverage': {'established': true},
                'actual_coverage': {'gaps_ms': []},
              },
            });
          }
          return jsonResponse({
            'id': docId,
            'title': 'Canonical synthetic Hansard',
            'current_revision': revisionId,
            'version': 6,
            'permitted_actions': ['request_approval_validation'],
            'blockers': [],
          });
        },
      );
      await api.tokens.restore();
      final op = Operations(
        api,
        () => WorkspaceAccess.fromJson(bootstrapJson()),
        recovery: EditorialMemoryRecovery(),
      );
      final session = EditorialSession(op);
      addTearDown(() {
        session.dispose();
        op.dispose();
        api.dispose();
      });
      await surface(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () => approveExactReport(context, session, docId),
            child: const Text('Inspect approval'),
          ),
        ),
        op,
        size: const Size(1000, 1100),
      );
      await tester.tap(find.text('Inspect approval'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Required approval statement'),
        'I independently checked the exact compiled revision and its coverage.',
      );
      await tester.tap(find.text('Give final approval'));
      await tester.pumpAndSettle();
      expect(sent!['expected_version'], 6);
      expect(sent!['compiled_revision_id'], revisionId);
      expect(sent!['checksum'], checksum);
      expect(sent!['statement'], contains('independently checked'));
      expect(sent!.containsKey('expected_revision'), false);
    },
  );

  testWidgets(
    'institutional completion uses newest submitted source as version receipt',
    (tester) async {
      Json? sent;
      final api = fakeApi(
        store: MemorySessionStore(testPair),
        handler: (o) {
          if (o.method == 'POST') {
            expect(
              o.path,
              'editorial/proceedings/proceeding/assignments/assignment/complete/',
            );
            sent = object(o.data);
            return jsonResponse({'id': 'assignment', 'status': 'completed'});
          }
          if (o.path == 'editorial/submissions/') {
            expect(o.queryParameters['reporter_assignment'], 'assignment');
            return jsonResponse({
              'count': 2,
              'next': null,
              'results': [
                {
                  'id': 'old',
                  'submitted_at': '2026-11-29T12:00:00Z',
                  'version': 20,
                },
                {
                  'id': 'new',
                  'submitted_at': '2026-11-30T12:00:00Z',
                  'version': 3,
                },
              ],
            });
          }
          expect(o.path, 'editorial/submissions/new/');
          return jsonResponse({'id': 'new', 'version': 3});
        },
      );
      await api.tokens.restore();
      final op = Operations(
        api,
        () => WorkspaceAccess.fromJson(bootstrapJson()),
        recovery: EditorialMemoryRecovery(),
      );
      final session = EditorialSession(op);
      addTearDown(() {
        session.dispose();
        op.dispose();
        api.dispose();
      });
      await surface(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () => completeEditorialAssignment(
              context,
              session,
              'proceeding',
              'assignment',
            ),
            child: const Text('Complete explicitly'),
          ),
        ),
        op,
      );
      await tester.tap(find.text('Complete explicitly'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(sent!['expected_version'], 3);
      expect(sent!['client_operation_id'], isNotEmpty);
    },
  );

  for (final source in ['manual', 'imported_text', 'ai_assisted']) {
    testWidgets(
      '$source working creation pins assignment and raw source without overwriting',
      (tester) async {
        Json? sent;
        final api = fakeApi(
          store: MemorySessionStore(testPair),
          handler: (o) {
            if (o.method == 'POST') {
              expect(o.path, workingRoot);
              sent = object(o.data);
              return jsonResponse({'id': docId});
            }
            if (o.path == 'recordings/recording/') {
              return jsonResponse({
                'id': 'recording',
                'title': 'Original recording',
                'proceeding': 'proceeding',
                'status': 'ready',
              });
            }
            if (o.path == 'proceedings/proceeding/') {
              return jsonResponse({
                'id': 'proceeding',
                'title': 'Synthetic committee sitting',
                'current_user_assignments': [
                  {
                    'id': 'assignment',
                    'scope': 'whole_proceeding',
                    'status': 'in_progress',
                  },
                ],
              });
            }
            return jsonResponse({'count': 0, 'next': null, 'results': []});
          },
        );
        await api.tokens.restore();
        final op = Operations(
          api,
          () => WorkspaceAccess.fromJson(bootstrapJson()),
          recovery: EditorialMemoryRecovery(),
        );
        final router = GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder: (context, state) => Scaffold(
                body: TextButton(
                  onPressed: () => createWorkingTranscript(
                    context,
                    op,
                    recordingId: 'recording',
                    rawTranscriptId: source == 'ai_assisted'
                        ? 'raw-version-7'
                        : null,
                  ),
                  child: const Text('Create working copy'),
                ),
              ),
            ),
            GoRoute(
              path: '/editorial/working/:id',
              builder: (_, _) =>
                  const Scaffold(body: Text('Working document opened')),
            ),
          ],
        );
        addTearDown(() {
          router.dispose();
          op.dispose();
          api.dispose();
        });
        await tester.binding.setSurfaceSize(const Size(900, 1000));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(
          ProviderScope(
            overrides: [operationsProvider.overrideWithValue(op)],
            child: MaterialApp.router(routerConfig: router),
          ),
        );
        await tester.tap(find.text('Create working copy'));
        await tester.pumpAndSettle();
        if (source == 'imported_text') {
          await tester.tap(find.text('Author manually'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Import pasted text').last);
          await tester.pumpAndSettle();
        }
        await tester.tap(find.text('Next'));
        await tester.pumpAndSettle();
        if (source != 'ai_assisted') {
          await tester.enterText(
            find.widgetWithText(
              TextFormField,
              source == 'manual'
                  ? 'Initial text (optional)'
                  : 'Paste transcript text',
            ),
            'Human-entered speech.',
          );
        }
        await tester.tap(find.text('Create working document'));
        await tester.pumpAndSettle();
        expect(sent!['source'], source);
        expect(sent!['reporter_assignment'], 'assignment');
        expect(sent!['recording'], 'recording');
        expect(sent!['client_creation_id'], isNotEmpty);
        expect(
          sent!['source_transcript'],
          source == 'ai_assisted' ? 'raw-version-7' : null,
        );
        expect(sent!.containsKey('operations'), false);
        expect(find.text('Working document opened'), findsOneWidget);
      },
    );
  }

  for (final width in [390.0, 1400.0]) {
    testWidgets(
      'professional editor preserves text and saves at width $width',
      (tester) async {
        final f = EditorFixture();
        await f.api.tokens.restore();
        addTearDown(f.dispose);
        await surface(
          tester,
          const TranscriptEditorScreen(id: docId),
          f.op,
          size: Size(width, 1000),
        );
        expect(find.text('Synthetic working transcript'), findsOneWidget);
        await tester.enterText(
          find.byType(TextField).last,
          'Reporter correction 😀.',
        );
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();
        expect(find.text('Saved'), findsOneWidget);
        expect(f.blocks.single['text'], 'Reporter correction 😀.');
        expect(tester.takeException(), null);
      },
    );
  }
}
