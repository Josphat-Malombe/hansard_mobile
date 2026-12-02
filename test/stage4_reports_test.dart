import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hansard_mobile/core/auth/user_profile.dart';
import 'package:hansard_mobile/features/editorial/editorial_controller.dart';
import 'package:hansard_mobile/features/operations/domain.dart';
import 'package:hansard_mobile/features/operations/operations.dart';
import 'package:hansard_mobile/features/reports/document_service.dart';
import 'package:hansard_mobile/features/reports/report_details.dart';
import 'package:hansard_mobile/features/reports/reports_screens.dart';
import 'package:hansard_mobile/features/reports/archive_screen.dart';

import 'support/fakes.dart';
import 'stage2_operations_test.dart'
    show MemoryRecovery, BodyAdapter, fixtureDirectory, removeFixture;

const artifactBytes = [37, 80, 68, 70, 45, 49];
Json artifact() => {
  'id': 'd',
  'format': 'pdf',
  'file_size': artifactBytes.length,
  'checksum': sha256.convert(artifactBytes).toString(),
  'safe_filename': 'synthetic.pdf',
};
Operations operations(dynamic api) => Operations(
  api,
  () => WorkspaceAccess.fromJson(bootstrapJson()),
  recovery: MemoryRecovery(),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final signed in [false, true]) {
    test(
      'private document stream verifies integrity and cleans up; signed=$signed',
      () async {
        final dir = await fixtureDirectory();
        addTearDown(() => removeFixture(dir));
        final api = fakeApi(
          store: MemorySessionStore(testPair),
          handler: (o) {
            if (o.path == 'reports/documents/d/')
              return jsonResponse(artifact());
            if (signed)
              return ResponseBody.fromBytes(
                [],
                302,
                headers: {
                  'location': [
                    'https://storage.example.test/file?signed=synthetic',
                  ],
                },
              );
            return ResponseBody.fromBytes(
              artifactBytes,
              200,
              headers: {
                'content-length': ['6'],
              },
            );
          },
        );
        await api.tokens.restore();
        final anonymous = Dio();
        anonymous.httpClientAdapter = BodyAdapter((o, _) async {
          expect(
            o.headers.keys.map((k) => k.toLowerCase()),
            isNot(contains('authorization')),
          );
          expect(o.uri.host, 'storage.example.test');
          return ResponseBody.fromBytes(
            artifactBytes,
            200,
            headers: {
              'content-length': ['6'],
            },
          );
        });
        final op = operations(api);
        final service = PrivateDocuments(
          op,
          directory: () async => dir,
          anonymousTransport: () => anonymous,
        );
        addTearDown(() {
          service.dispose();
          op.dispose();
          api.dispose();
        });
        final path = await service.download('d');
        expect(await File(path).readAsBytes(), artifactBytes);
        expect(path, contains('hansard_documents'));
        await service.release(path);
        expect(await File(path).exists(), isFalse);
      },
    );
  }
  test('checksum mismatch removes the incomplete private artifact', () async {
    final dir = await fixtureDirectory();
    addTearDown(() => removeFixture(dir));
    final api = fakeApi(
      store: MemorySessionStore(testPair),
      handler: (o) => o.path.endsWith('/download/')
          ? ResponseBody.fromBytes([1, 2, 3, 4, 5, 6], 200)
          : jsonResponse(artifact()),
    );
    await api.tokens.restore();
    final op = operations(api);
    final service = PrivateDocuments(op, directory: () async => dir);
    addTearDown(() {
      service.dispose();
      op.dispose();
      api.dispose();
    });
    await expectLater(service.download('d'), throwsA(anything));
    expect(service.files, isEmpty);
    expect(
      await dir.list(recursive: true).where((e) => e is File).toList(),
      isEmpty,
    );
  });
  test('publication delivery never requests broad artifact metadata', () async {
    final dir = await fixtureDirectory();
    addTearDown(() => removeFixture(dir));
    final api = fakeApi(
      store: MemorySessionStore(testPair),
      handler: (o) {
        expect(o.path.startsWith('reports/publications/p/'), isTrue);
        return o.path.endsWith('/download/')
            ? ResponseBody.fromBytes(
                artifactBytes,
                200,
                headers: {
                  'content-length': ['6'],
                },
              )
            : jsonResponse({
                'document_checksum': sha256.convert(artifactBytes).toString(),
                'permitted_actions': ['read', 'download'],
                'document': 'hidden-artifact',
              });
      },
    );
    await api.tokens.restore();
    final op = operations(api);
    final service = PrivateDocuments(op, directory: () async => dir);
    addTearDown(() {
      service.dispose();
      op.dispose();
      api.dispose();
    });
    final path = await service.download('p', publication: true);
    expect(await File(path).exists(), isTrue);
    service.clear();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(await File(path).exists(), isFalse);
  });
  test('download cancellation cannot activate private bytes', () async {
    final dir = await fixtureDirectory();
    addTearDown(() => removeFixture(dir));
    final gate = Completer<void>(), entered = Completer<void>();
    final api = fakeApi(
      store: MemorySessionStore(testPair),
      handler: (o) async {
        if (!o.path.endsWith('/download/')) return jsonResponse(artifact());
        entered.complete();
        await gate.future;
        return ResponseBody.fromBytes(artifactBytes, 200);
      },
    );
    await api.tokens.restore();
    final op = operations(api);
    final service = PrivateDocuments(op, directory: () async => dir);
    addTearDown(() {
      service.dispose();
      op.dispose();
      api.dispose();
    });
    final pending = expectLater(service.download('d'), throwsA(anything));
    await entered.future;
    service.cancel('document:d');
    gate.complete();
    await pending;
    expect(service.files, isEmpty);
  });
  test(
    'generation polling uses nested job status and stops for partial/success',
    () {
      expect(
        activeJob({
          'job': {'status': 'queued'},
        }),
        isTrue,
      );
      expect(
        activeJob({
          'job': {'status': 'running'},
        }),
        isTrue,
      );
      expect(
        activeJob({
          'job': {'status': 'partial'},
        }),
        isFalse,
      );
      expect(
        activeJob({
          'job': {'status': 'succeeded'},
        }),
        isFalse,
      );
    },
  );
  for (final approved in [false, true]) {
    testWidgets(
      'export creation pins exact ${approved ? 'approved checksum' : 'working revision'}',
      (tester) async {
        Json? captured;
        final api = fakeApi(
          store: MemorySessionStore(testPair),
          handler: (o) {
            if (o.path == 'reports/exports/') {
              captured = object(o.data);
              return jsonResponse({'id': 'export'}, 201);
            }
            if (o.path == 'editorial/working-transcripts/w/')
              return jsonResponse({
                'id': 'w',
                'recording': 'r',
                'revision_number': 7,
                'title': 'Synthetic draft',
              });
            if (o.path == 'recordings/r/')
              return jsonResponse({'proceeding': 'p'});
            if (o.path == 'reports/approved-sources/')
              return jsonResponse({
                'count': 1,
                'next': null,
                'results': [
                  {
                    'compiled_report': 'c',
                    'compiled_report_revision': 'revision',
                    'checksum': 'a' * 64,
                    'title': 'Approved synthetic report',
                  },
                ],
              });
            if (o.path == 'reports/capabilities/')
              return jsonResponse({'pdf_available': true});
            return jsonResponse({
              'count': 1,
              'next': null,
              'results': o.path.contains('/versions/')
                  ? [
                      {
                        'id': 'v',
                        'version_number': 1,
                        'finalized_at': '2026-11-30T10:00:00Z',
                      },
                    ]
                  : [
                      {'id': 't', 'name': 'General template'},
                    ],
            });
          },
        );
        await api.tokens.restore();
        final op = operations(api);
        final session = EditorialSession(op);
        final router = GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder: (context, _) => Scaffold(
                body: TextButton(
                  onPressed: () => generateDocument(
                    context,
                    session,
                    workingId: approved ? null : 'w',
                    approved: approved ? {'compiled_report': 'c'} : null,
                  ),
                  child: const Text('Create export'),
                ),
              ),
            ),
            GoRoute(
              path: '/reports/exports/:id',
              builder: (_, _) => const Scaffold(body: Text('Created export')),
            ),
          ],
        );
        addTearDown(() {
          router.dispose();
          session.dispose();
          op.dispose();
          api.dispose();
        });
        await tester.pumpWidget(
          ProviderScope(
            overrides: [operationsProvider.overrideWithValue(op)],
            child: MaterialApp.router(routerConfig: router),
          ),
        );
        await tester.tap(find.text('Create export'));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(ListTile).first);
        await tester.pumpAndSettle();
        await tester.tap(find.byType(ListTile).first);
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Generate'));
        await tester.pumpAndSettle();
        expect(captured?['export_type'], approved ? 'approved' : 'draft');
        expect(captured?['template_version'], 'v');
        expect(captured?['formats'], ['docx', 'pdf']);
        expect(captured?['client_creation_id'], isNotEmpty);
        if (approved) {
          expect(captured?['source_checksum'], 'a' * 64);
          expect(captured?['compiled_report_revision'], 'revision');
        } else {
          expect(captured?['expected_revision'], 7);
        }
        expect(find.text('Created export'), findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
  for (final width in [390.0, 1280.0]) {
    testWidgets('archive paginates supported query at width $width', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(Size(width, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final api = fakeApi(
        store: MemorySessionStore(testPair),
        handler: (o) {
          expect(o.path, 'reports/archive/');
          expect(o.queryParameters['kind'], 'published');
          return jsonResponse({
            'count': 1,
            'next': null,
            'results': [
              {
                'id': 'p',
                'kind': 'published',
                'title': 'Fictional parliamentary library',
                'sitting_date': '2026-11-30',
                'format': 'pdf',
                'publication_reference': 'TRAINING',
              },
            ],
          });
        },
      );
      await api.tokens.restore();
      final op = operations(api);
      addTearDown(() {
        op.dispose();
        api.dispose();
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [operationsProvider.overrideWithValue(op)],
          child: const MaterialApp(home: Scaffold(body: ArchiveScreen())),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Fictional parliamentary library'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
  testWidgets('partial generation retains successful Word document', (
    tester,
  ) async {
    final api = fakeApi(
      store: MemorySessionStore(testPair),
      handler: (o) => o.path.endsWith('/documents/')
          ? jsonResponse({
              'count': 1,
              'next': null,
              'results': [
                {
                  'id': 'doc',
                  'safe_filename': 'Ready Word.docx',
                  'format': 'docx',
                  'file_size': 100,
                },
              ],
            })
          : jsonResponse({
              'metadata_snapshot': {'title': 'Partial output'},
              'export_type': 'approved',
              'job': {
                'status': 'partial',
                'format_errors': {'pdf': 'converter_unavailable'},
              },
              'available_formats': ['docx'],
              'permitted_actions': ['read'],
            }),
    );
    await api.tokens.restore();
    final op = operations(api);
    addTearDown(() {
      op.dispose();
      api.dispose();
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [operationsProvider.overrideWithValue(op)],
        child: const MaterialApp(
          home: Scaffold(body: ExportDetailScreen(id: 'e')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Ready Word.docx'), findsOneWidget);
    expect(find.textContaining('Some formats are ready'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
