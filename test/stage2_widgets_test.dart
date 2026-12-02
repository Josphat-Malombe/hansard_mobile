import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hansard_mobile/core/auth/user_profile.dart';
import 'package:hansard_mobile/core/theme/studio_theme.dart';
import 'package:hansard_mobile/features/dashboard/operational_dashboard.dart';
import 'package:hansard_mobile/features/operations/domain.dart';
import 'package:hansard_mobile/features/operations/operations.dart';
import 'package:hansard_mobile/features/proceedings/proceedings_screens.dart';
import 'package:hansard_mobile/features/transcription/transcription_screens.dart';

import 'support/fakes.dart';

class WidgetRecovery implements RecoveryStore {
  @override
  Future<Json> read() async => {};
  @override
  Future<void> write(Json data) async {}
}

void main() {
  testWidgets(
    'eligible owner submits actual transcription input only after consent',
    (tester) async {
      final user = profileJson();
      user['permissions'] = [
        ...user['permissions'] as List,
        'transcription.process_external_public',
      ];
      Json? submitted;
      final api = fakeApi(
        store: MemorySessionStore(testPair),
        handler: (o) {
          if (o.path == 'bootstrap/') {
            return jsonResponse({
              ...bootstrapJson(user: user),
              'transcription': {'permitted': true},
            });
          }
          if (o.path == 'transcription/capabilities/') {
            return jsonResponse({
              'configured': true,
              'external_enabled': true,
              'languages': ['en', 'sw', 'mixed', 'auto'],
              'models': ['fixture-model'],
              'default_model': 'fixture-model',
              'diarization': {'enabled': false},
            });
          }
          if (o.path == 'proceedings/p/') {
            return jsonResponse({
              'id': 'p',
              'classification': 'public_source',
              'created_by': user['id'],
              'current_user_assignments': [],
            });
          }
          expect(o.path, 'recordings/r/transcription-jobs/');
          submitted = object(o.data);
          return jsonResponse({'id': 'job'});
        },
      );
      await api.tokens.restore();
      final op = Operations(
        api,
        () => WorkspaceAccess.fromJson(bootstrapJson(user: user)),
        recovery: WidgetRecovery(),
      );
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (context, state) => Scaffold(
              body: TextButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => const TranscriptionDialog(
                    recording: {
                      'id': 'r',
                      'proceeding': 'p',
                      'title': 'Synthetic ready audio',
                      'status': 'ready',
                    },
                  ),
                ),
                child: const Text('Configure transcription'),
              ),
            ),
          ),
          GoRoute(
            path: '/transcription/jobs/:id',
            builder: (_, state) => const Scaffold(body: Text('Job accepted')),
          ),
        ],
      );
      addTearDown(() {
        router.dispose();
        op.dispose();
        api.dispose();
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [operationsProvider.overrideWithValue(op)],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.tap(find.text('Configure transcription'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Start transcription'),
            )
            .onPressed,
        isNull,
      );
      expect(submitted, isNull);
      await tester.ensureVisible(find.byType(CheckboxListTile));
      await tester.tap(find.byType(CheckboxListTile));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(FilledButton, 'Start transcription'),
      );
      await tester.pumpAndSettle();
      expect(submitted?['language_mode'], 'mixed');
      expect(submitted?['model_name'], 'fixture-model');
      expect(submitted?.containsKey('reporter_assignment'), isFalse);
      expect(
        submitted?['client_creation_id'],
        matches(RegExp(r'^[0-9a-f-]{36}$')),
      );
      expect(find.text('Job accepted'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  for (final size in [const Size(390, 844), const Size(1440, 1000)]) {
    testWidgets('operational dashboard renders actual data at $size', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final api = fakeApi(
        store: MemorySessionStore(testPair),
        handler: (o) {
          if (o.path == 'dashboard/') {
            return jsonResponse({
              'sections': {
                'reporter': {
                  'counts': {'assigned_proceedings': 7},
                  'recent': [
                    {
                      'resource_type': 'proceeding',
                      'resource_id': 'synthetic',
                      'title': 'Synthetic committee hearing',
                      'status': 'draft',
                    },
                  ],
                },
              },
            });
          }
          return jsonResponse({'count': 0, 'next': null, 'results': []});
        },
      );
      await api.tokens.restore();
      final op = Operations(
        api,
        () => WorkspaceAccess.fromJson(bootstrapJson()),
        recovery: WidgetRecovery(),
      );
      addTearDown(() {
        op.dispose();
        api.dispose();
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [operationsProvider.overrideWithValue(op)],
          child: MaterialApp(
            theme: StudioTheme.build(Brightness.light),
            home: const Scaffold(body: OperationalDashboard()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Welcome, Amani.'), findsOneWidget);
      expect(find.text('7'), findsOneWidget);
      expect(find.text('Synthetic committee hearing'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
  testWidgets('My Work displays real intervals and filters loaded statuses', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(430, 932);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final api = fakeApi(
      store: MemorySessionStore(testPair),
      handler: (o) {
        expect(o.path, 'proceedings/my-assignments/');
        expect(o.queryParameters, isEmpty);
        return jsonResponse({
          'count': 2,
          'next': null,
          'results': [
            {
              'id': 'a',
              'proceeding': {'id': 'p', 'title': 'Synthetic hearing'},
              'scope': 'segment',
              'start_offset_ms': 1000,
              'end_offset_ms': 9000,
              'status': 'assigned',
              'due_at': '2026-12-01T09:00:00+03:00',
            },
            {
              'id': 'b',
              'proceeding': {'id': 'q', 'title': 'Completed hearing'},
              'scope': 'whole_proceeding',
              'status': 'completed',
            },
          ],
        });
      },
    );
    await api.tokens.restore();
    final op = Operations(
      api,
      () => WorkspaceAccess.fromJson(bootstrapJson()),
      recovery: WidgetRecovery(),
    );
    addTearDown(() {
      op.dispose();
      api.dispose();
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [operationsProvider.overrideWithValue(op)],
        child: MaterialApp(
          theme: StudioTheme.build(Brightness.dark),
          home: const Scaffold(body: ProceedingsScreen(mode: 'my-work')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('00:00:01–00:00:09'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, 'completed'));
    await tester.pumpAndSettle();
    expect(find.text('Completed hearing'), findsOneWidget);
    expect(find.text('Synthetic hearing'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
