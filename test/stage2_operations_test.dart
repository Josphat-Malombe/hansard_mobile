import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hansard_mobile/core/auth/auth_controller.dart';
import 'package:hansard_mobile/core/auth/user_profile.dart';
import 'package:hansard_mobile/core/errors/api_failure.dart';
import 'package:hansard_mobile/core/routing/app_router.dart';
import 'package:hansard_mobile/features/operations/domain.dart';
import 'package:hansard_mobile/features/operations/operations.dart';
import 'package:hansard_mobile/features/recordings/upload_service.dart';
import 'package:hansard_mobile/features/recordings/studio_audio.dart';

import 'support/fakes.dart';

class MemoryRecovery implements RecoveryStore {
  Json value = {};
  int writes = 0;
  @override
  Future<Json> read() async => object(jsonDecode(jsonEncode(value)));
  @override
  Future<void> write(Json data) async {
    writes++;
    value = object(jsonDecode(jsonEncode(data)));
  }
}

class BodyAdapter implements HttpClientAdapter {
  BodyAdapter(this.handler);
  final Future<ResponseBody> Function(RequestOptions, List<int>) handler;
  @override
  Future<ResponseBody> fetch(
    RequestOptions o,
    Stream<Uint8List>? stream,
    Future<void>? cancel,
  ) async {
    final bytes = <int>[];
    if (stream != null) {
      await for (final chunk in stream) {
        bytes.addAll(chunk);
      }
    }
    return handler(o, bytes);
  }

  @override
  void close({bool force = false}) {}
}

Operations operationFor(dynamic api, MemoryRecovery recovery) => Operations(
  api,
  () => WorkspaceAccess.fromJson(bootstrapJson()),
  recovery: recovery,
);
Future<Directory> fixtureDirectory() async =>
    Directory.systemTemp.createTemp('hansard-stage2-');
Future<void> removeFixture(Directory dir) async {
  final root = await Directory.systemTemp.resolveSymbolicLinks();
  final path = await dir.resolveSymbolicLinks();
  if (!path.toLowerCase().startsWith(
    '$root${Platform.pathSeparator}hansard-stage2-'.toLowerCase(),
  )) {
    throw StateError('Unexpected test directory');
  }
  await dir.delete(recursive: true);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'proceeding filters and pagination preserve actual API names and next link',
    () async {
      final api = fakeApi(
        store: MemorySessionStore(testPair),
        handler: (o) {
          expect(o.path, 'proceedings/');
          expect(o.queryParameters, {
            'assigned_to_me': true,
            'date_from': '2026-11-01',
          });
          return jsonResponse({
            'count': 26,
            'next': 'https://studio.example.test/api/v1/proceedings/?page=2',
            'results': [
              {'id': 'first'},
            ],
          });
        },
      );
      await api.tokens.restore();
      final op = operationFor(api, MemoryRecovery());
      addTearDown(() {
        op.dispose();
        api.dispose();
      });
      final page = await op.page(
        'proceedings/',
        query: {'assigned_to_me': true, 'date_from': '2026-11-01'},
      );
      expect(page.count, 26);
      expect(page.next, contains('page=2'));
      expect(page.items.single['id'], 'first');
    },
  );
  test(
    'uncertain creation retains exact UUID and payload for deliberate retry',
    () async {
      var offline = true;
      final ids = <String>[];
      final api = fakeApi(
        store: MemorySessionStore(testPair),
        handler: (o) {
          ids.add(o.data['client_creation_id'] as String);
          if (offline) disconnected(o);
          return jsonResponse({'id': 'created'});
        },
      );
      await api.tokens.restore();
      final store = MemoryRecovery();
      final op = operationFor(api, store);
      addTearDown(() {
        op.dispose();
        api.dispose();
      });
      await expectLater(
        op.create('proceeding:new', 'proceedings/', {
          'sitting_date': '2026-11-30',
          'proceeding_type': 'other',
          'houses': [
            {'house': 'house-id'},
          ],
        }),
        throwsA(isA<ApiFailure>()),
      );
      expect(object(store.value['creations']), contains('proceeding:new'));
      offline = false;
      await op.retryCreation('proceeding:new');
      expect(ids.length, 2);
      expect(ids.first, ids.last);
      expect(object(store.value['creations']), isEmpty);
    },
  );
  test(
    'concurrent creation taps share one request and journal entry',
    () async {
      final gate = Completer<void>();
      var count = 0;
      final api = fakeApi(
        store: MemorySessionStore(testPair),
        handler: (o) async {
          count++;
          await gate.future;
          return jsonResponse({'id': 'job'});
        },
      );
      await api.tokens.restore();
      final op = operationFor(api, MemoryRecovery());
      addTearDown(() {
        op.dispose();
        api.dispose();
      });
      final first = op.create('asr:r', 'recordings/r/transcription-jobs/', {
        'language_mode': 'mixed',
      });
      final second = op.create('asr:r', 'recordings/r/transcription-jobs/', {
        'language_mode': 'mixed',
      });
      gate.complete();
      await Future.wait([first, second]);
      expect(count, 1);
    },
  );
  test('changed uncertain creation payload is rejected instead of receiving a new ID', () async {
    final api = fakeApi(
      store: MemorySessionStore(testPair),
      handler: disconnected,
    );
    await api.tokens.restore();
    final op = operationFor(api, MemoryRecovery());
    addTearDown(() {
      op.dispose();
      api.dispose();
    });
    await expectLater(
      op.create('asr:r', 'recordings/r/transcription-jobs/', {
        'language_mode': 'en',
      }),
      throwsA(isA<ApiFailure>()),
    );
    await expectLater(
      op.create('asr:r', 'recordings/r/transcription-jobs/', {
        'language_mode': 'sw',
      }),
      throwsA(isA<ApiFailure>()),
    );
    expect((api.dio.httpClientAdapter as FakeAdapter).requests.length, 1);
  });
  test('active jobs poll, lifecycle suspension stops polling, terminal jobs do not poll', () async {
    var status = 'running';
    final api = fakeApi(
      store: MemorySessionStore(testPair),
      handler: (_) => jsonResponse({'id': 'j', 'status': status}),
    );
    await api.tokens.restore();
    final op = operationFor(api, MemoryRecovery());
    final c = ResourceController(op, 'transcription/jobs/j/', poll: true);
    addTearDown(() {
      c.dispose();
      op.dispose();
      api.dispose();
    });
    await c.refresh();
    expect(c.pollingScheduled, isTrue);
    op.didChangeAppLifecycleState(AppLifecycleState.inactive);
    expect(c.pollingScheduled, isFalse);
    op.foreground = true;
    status = 'succeeded';
    await c.refresh();
    expect(c.pollingScheduled, isFalse);
  });
  test(
    'revoked workspace clears previously loaded confidential state',
    () async {
      var revoked = false;
      final api = fakeApi(
        store: MemorySessionStore(testPair),
        handler: (_) => revoked
            ? rejected(403)
            : jsonResponse({'id': 'private', 'title': 'synthetic record'}),
      );
      await api.tokens.restore();
      final op = operationFor(api, MemoryRecovery());
      final c = ResourceController(op, 'recordings/private/');
      addTearDown(() {
        c.dispose();
        op.dispose();
        api.dispose();
      });
      await c.refresh();
      expect(c.detail, isNotNull);
      revoked = true;
      await c.refresh();
      expect(c.detail, isNull);
      expect(c.failure!.status, 403);
    },
  );
  test('session closure cancels pending requests and does not publish old responses', () async {
    final gate = Completer<void>();
    final entered = Completer<void>();
    final api = fakeApi(
      store: MemorySessionStore(testPair),
      handler: (o) async {
        entered.complete();
        await gate.future;
        return jsonResponse({'id': 'old'});
      },
    );
    await api.tokens.restore();
    final op = operationFor(api, MemoryRecovery());
    final request = op.get('proceedings/old/');
    final assertion = expectLater(request, throwsA(isA<ApiFailure>()));
    await entered.future;
    op.dispose();
    gate.complete();
    await assertion;
    expect(op.journal, isEmpty);
    api.dispose();
  });
  test('interval intersection never expands assigned boundaries', () {
    final intervals = AudioInterval.fromAssignments(
      [
        {
          'scope': 'segment',
          'status': 'assigned',
          'start_offset_ms': 12000,
          'end_offset_ms': 18000,
        },
      ],
      10000,
      20000,
    );
    expect(intervals.single.startMs, 2000);
    expect(intervals.single.endMs, 8000);
    expect(intervals.single.covers(1000, 7000), isFalse);
    expect(intervals.single.covers(2000, 8000), isTrue);
    expect(AudioInterval.fromAssignments([], null, 2000), isEmpty);
  });
  test('segment synchronization uses nullable integer milliseconds and half-open intervals', () {
    final segment = TranscriptSegment({
      'id': 's',
      'start_offset_ms': 1001,
      'end_offset_ms': 2002,
      'text': 'Synthetic Kiswahili text',
      'quality_flags': ['overlap'],
    });
    expect(segment.activeAt(1001), isTrue);
    expect(segment.activeAt(2002), isFalse);
    expect(timeLabel(3601000), '01:00:01');
    expect(
      TranscriptSegment({'id': 'n', 'text': 'No timing'}).activeAt(1),
      isFalse,
    );
  });
  test('nested transcript routes require effective view grants', () {
    final access = WorkspaceAccess(
      user: UserProfile.fromJson(
        profileJson(permissions: [], groups: ['Reporter']),
      ),
    );
    expect(
      sessionRedirect(
        SessionState(SessionPhase.authenticated, access: access),
        Uri.parse('/transcripts/12345678-1234-1234-1234-123456789012'),
      ),
      '/access-denied',
    );
    expect(
      sessionRedirect(
        SessionState(SessionPhase.authenticated, access: access),
        Uri.parse('/recordings/12345678-1234-1234-1234-123456789012'),
      ),
      '/access-denied',
    );
  });
  test('streamed authenticated byte ranges use shared refresh and never query tokens', () async {
    final api = fakeApi(
      store: MemorySessionStore(testPair),
      authHandler: (_) =>
          jsonResponse({'access': 'new-access', 'refresh': 'new-refresh'}),
    );
    await api.tokens.restore();
    api.dio.httpClientAdapter = BodyAdapter((o, bytes) async {
      expect(o.uri.queryParameters.containsKey('token'), isFalse);
      expect(o.headers['Range'], 'bytes=2-4');
      if (o.headers['Authorization'] == 'Bearer fixture-access') {
        return rejected();
      }
      expect(o.headers['Authorization'], 'Bearer new-access');
      return ResponseBody.fromBytes(
        [2, 3, 4],
        206,
        headers: {
          'content-range': ['bytes 2-4/10'],
          'content-length': ['3'],
          'content-type': ['audio/flac'],
        },
      );
    });
    final op = operationFor(api, MemoryRecovery());
    addTearDown(() {
      op.dispose();
      api.dispose();
    });
    final response = await AuthenticatedAudioSource(
      op,
      'recordings/r/playback/',
      {},
    ).request(2, 5);
    expect(response.sourceLength, 10);
    expect(response.offset, 2);
    expect(await response.stream.expand((b) => b).toList(), [2, 3, 4]);
  });
  test(
    'signed audio delivery uses a separate anonymous HTTPS transport',
    () async {
      final api = fakeApi(store: MemorySessionStore(testPair));
      await api.tokens.restore();
      api.dio.httpClientAdapter = BodyAdapter((o, _) async {
        expect(o.headers['Authorization'], 'Bearer fixture-access');
        return ResponseBody.fromBytes(
          [],
          302,
          headers: {
            'location': [
              'https://audio.example.test/object?signature=synthetic',
            ],
          },
        );
      });
      final anonymous = Dio();
      anonymous.httpClientAdapter = BodyAdapter((o, _) async {
        expect(o.uri.host, 'audio.example.test');
        expect(
          o.headers.keys.map((k) => k.toLowerCase()),
          isNot(contains('authorization')),
        );
        expect(o.headers['Range'], 'bytes=0-2');
        return ResponseBody.fromBytes(
          [1, 2, 3],
          206,
          headers: {
            'content-range': ['bytes 0-2/10'],
            'content-length': ['3'],
          },
        );
      });
      final op = operationFor(api, MemoryRecovery());
      addTearDown(() {
        op.dispose();
        api.dispose();
      });
      final response = await AuthenticatedAudioSource(
        op,
        'recordings/r/playback/',
        {},
        anonymousTransport: () => anonymous,
      ).request(0, 3);
      expect(await response.stream.expand((b) => b).toList(), [1, 2, 3]);
    },
  );
  test(
    'insecure signed audio addresses are rejected before delivery',
    () async {
      final api = fakeApi(store: MemorySessionStore(testPair));
      await api.tokens.restore();
      api.dio.httpClientAdapter = BodyAdapter(
        (o, _) async => ResponseBody.fromBytes(
          [],
          302,
          headers: {
            'location': ['http://audio.example.test/object'],
          },
        ),
      );
      final op = operationFor(api, MemoryRecovery());
      addTearDown(() {
        op.dispose();
        api.dispose();
      });
      await expectLater(
        AuthenticatedAudioSource(op, 'recordings/r/playback/', {}).request(),
        throwsA(isA<ApiFailure>()),
      );
    },
  );
  test('whole-file and part checksums are streamed and exact', () async {
    final dir = await fixtureDirectory();
    addTearDown(() => removeFixture(dir));
    final file = File('${dir.path}/synthetic.wav');
    await file.writeAsBytes(utf8.encode('abcdefghij'));
    expect(
      await fileChecksum(file.path),
      sha256.convert(utf8.encode('abcdefghij')).toString(),
    );
    expect(
      await fileChecksum(file.path, start: 4, end: 8),
      sha256.convert(utf8.encode('efgh')).toString(),
    );
  });
  for (final scenario in ['complete', 'interrupt', 'cancel', 'creation']) {
    final interrupt = scenario == 'interrupt';
    final pauseDuringPart = scenario == 'cancel';
    final uncertainCreation = scenario == 'creation';
    test(
      'multipart upload $scenario preserves integrity and recovery',
      () async {
        final dir = await fixtureDirectory();
        addTearDown(() => removeFixture(dir));
        final source = File('${dir.path}/source.wav');
        await source.writeAsBytes(utf8.encode('abcdefghi'));
        final recovery = MemoryRecovery();
        final api = fakeApi(store: MemorySessionStore(testPair));
        await api.tokens.restore();
        final op = operationFor(api, recovery);
        final uploader = UploadService(op, directory: () async => dir);
        addTearDown(() {
          uploader.dispose();
          op.dispose();
          api.dispose();
        });
        final accepted = <int>{};
        final puts = <int>[];
        var broken = false;
        var creates = 0;
        var lostCreationResponse = false;
        String? localId;
        final creationIds = <String>[];
        Json session() => {
          'id': 'u',
          'part_size': 4,
          'total_parts': 3,
          'status': 'uploading',
          'is_expired': false,
          'progress': {
            'missing_parts': [
              1,
              2,
              3,
            ].where((n) => !accepted.contains(n)).toList(),
            'accepted_bytes': accepted.fold<int>(
              0,
              (sum, n) => sum + (n == 3 ? 1 : 4),
            ),
          },
        };
        api.dio.httpClientAdapter = BodyAdapter((o, bytes) async {
          if (o.path == 'proceedings/p/recordings/' && o.method == 'POST') {
            creates++;
            creationIds.add(
              object(jsonDecode(utf8.decode(bytes)))['client_creation_id']
                  as String,
            );
            if (uncertainCreation && !lostCreationResponse) {
              lostCreationResponse = true;
              disconnected(o);
            }
            return jsonResponse({'id': 'r'});
          }
          if (o.path == 'recordings/r/') {
            return jsonResponse({
              'id': 'r',
              'has_original': false,
              'permitted_actions': ['upload'],
            });
          }
          if (o.path == 'recordings/r/uploads/') return jsonResponse(session());
          if (o.path == 'uploads/u/') return jsonResponse(session());
          if (o.path.contains('/parts/')) {
            final number = int.parse(o.path.split('/')[3]);
            puts.add(number);
            expect(
              o.headers['X-Part-SHA256'],
              sha256.convert(bytes).toString(),
            );
            expect(bytes.length, o.headers['Content-Length']);
            accepted.add(number);
            if (interrupt && !broken) {
              broken = true;
              disconnected(o);
            }
            if (pauseDuringPart && !broken) {
              broken = true;
              uploader.pause(localId!);
            }
            return jsonResponse({'part_number': number});
          }
          if (o.path == 'uploads/u/complete/') {
            expect(accepted, {1, 2, 3});
            return jsonResponse({'id': 'r', 'has_original': true});
          }
          throw StateError('Unexpected fixture request ${o.path}');
        });
        final item = await uploader.importFile(
          source.path,
          'source.wav',
          'p',
          'Synthetic recording',
          {
            'formats': ['wav'],
            'max_bytes': 100,
          },
        );
        localId = item['local_id'] as String;
        await uploader.run(item);
        if (interrupt || pauseDuringPart || uncertainCreation) {
          expect((await uploader.pending()).length, 1);
          expect(await File(item['path'] as String).exists(), isTrue);
          await uploader.run(item);
        }
        expect(await uploader.pending(), isEmpty);
        expect(creates, uncertainCreation ? 2 : 1);
        expect(creationIds.toSet().length, 1);
        expect(puts, [1, 2, 3]);
        expect(await source.exists(), isTrue);
        expect(await File(item['path'] as String).exists(), isFalse);
      },
    );
  }
}
