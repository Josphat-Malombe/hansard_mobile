import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hansard_mobile/core/api/page_result.dart';
import 'package:hansard_mobile/core/auth/auth_controller.dart';
import 'package:hansard_mobile/core/auth/user_profile.dart';
import 'package:hansard_mobile/core/config/app_config.dart';
import 'package:hansard_mobile/core/errors/api_failure.dart';
import 'package:hansard_mobile/core/routing/app_router.dart';
import 'package:hansard_mobile/core/routing/destinations.dart';
import 'package:hansard_mobile/core/utils/validators.dart';

import 'support/fakes.dart';

void main() {
  final emptyAccess = WorkspaceAccess(
    user: UserProfile.fromJson(
      profileJson(permissions: [], groups: ['Publisher']),
    ),
  );
  final reporter = WorkspaceAccess.fromJson(bootstrapJson());
  test('group labels do not grant navigation', () {
    expect(
      availableDestinations(emptyAccess).map((item) => item.area).toSet(),
      {WorkspaceArea.overview, WorkspaceArea.profile},
    );
  });
  test('custom groups and direct permissions grant relevant screens', () {
    final areas = availableDestinations(reporter).map((item) => item.area);
    expect(areas, contains(WorkspaceArea.proceedings));
    expect(areas, contains(WorkspaceArea.myWork));
    expect(areas, isNot(contains(WorkspaceArea.review)));
    expect(areas, isNot(contains(WorkspaceArea.archive)));
  });
  test('review requires both effective capability and view grant', () {
    final access = WorkspaceAccess(
      user: UserProfile.fromJson(
        profileJson(permissions: ['editorial.view_review']),
      ),
      capabilities: {'review': true},
    );
    expect(
      availableDestinations(access).map((item) => item.area),
      contains(WorkspaceArea.review),
    );
    expect(
      availableDestinations(WorkspaceAccess(user: access.user))
          .map((item) => item.area),
      isNot(contains(WorkspaceArea.review)),
    );
  });
  test('inactive accounts have no destinations or operations', () {
    final access = WorkspaceAccess(
      user: UserProfile.fromJson({...profileJson(), 'is_active': false}),
      capabilities: {'review': true},
    );
    expect(availableDestinations(access), isEmpty);
    expect(access.can('review'), isFalse);
  });
  test(
    'resource action requires server permitted_actions, not a group label',
    () {
      expect(reporter.permitsAction(['read'], 'edit'), isFalse);
      expect(reporter.permitsAction(['read'], 'read'), isTrue);
    },
  );
  test('protected deep link redirects to login and retains safe intent', () {
    final redirect = sessionRedirect(
      const SessionState(SessionPhase.signedOut),
      Uri.parse('/proceedings'),
    );
    expect(Uri.parse(redirect!).path, '/login');
    expect(Uri.parse(redirect).queryParameters['from'], '/proceedings');
  });
  test('session restoration gates direct routes', () {
    expect(
      Uri.parse(
        sessionRedirect(
          const SessionState(SessionPhase.starting),
          Uri.parse('/profile'),
        )!,
      ).path,
      '/session',
    );
    expect(
      Uri.parse(
        sessionRedirect(
          const SessionState(SessionPhase.unavailable),
          Uri.parse('/review'),
        )!,
      ).path,
      '/session',
    );
  });
  test('authenticated direct unauthorized routes go to access denied', () {
    expect(
      sessionRedirect(
        SessionState(SessionPhase.authenticated, access: emptyAccess),
        Uri.parse('/review'),
      ),
      '/access-denied',
    );
    expect(
      sessionRedirect(
        SessionState(SessionPhase.authenticated, access: reporter),
        Uri.parse('/proceedings'),
      ),
      isNull,
    );
  });
  test(
    'external and unrecognized redirect targets cannot become open redirects',
    () {
      expect(
        sessionRedirect(
          SessionState(SessionPhase.authenticated, access: reporter),
          Uri.parse('/login?from=https://evil.test'),
        ),
        '/overview',
      );
      expect(
        sessionRedirect(
          SessionState(SessionPhase.authenticated, access: reporter),
          Uri.parse('/login?from=/proceedings'),
        ),
        '/proceedings',
      );
    },
  );
  test('production configuration requires HTTPS and v1 contract', () {
    expect(
      () =>
          AppConfig(baseUrl: 'http://studio.example/api/v1/', allowHttp: false),
      throwsFormatException,
    );
    expect(
      () => AppConfig(baseUrl: 'https://studio.example/api/'),
      throwsFormatException,
    );
    expect(
      () => AppConfig(baseUrl: 'https://user:password@studio.example/api/v1/'),
      throwsFormatException,
    );
    expect(
      () => AppConfig(baseUrl: 'https://studio.example/api/v1/?token=secret'),
      throwsFormatException,
    );
  });
  test(
    'API scope disallows external, redirected and parent-path destinations',
    () {
      final config = AppConfig(baseUrl: 'https://studio.example/api/v1/');
      expect(config.permits(Uri.parse('https://evil.test/api/v1/')), isFalse);
      expect(
        config.permits(Uri.parse('https://studio.example/api/v1/../../admin/')),
        isFalse,
      );
      expect(
        config.permits(Uri.parse('http://studio.example/api/v1/auth/me/')),
        isFalse,
      );
      expect(
        config.permits(
          Uri.parse('https://studio.example/api/v1/proceedings/?page=2'),
        ),
        isTrue,
      );
    },
  );
  test('client never sends credentials to an external origin', () async {
    final api = fakeApi(store: MemorySessionStore(testPair));
    addTearDown(api.dispose);
    await api.tokens.restore();
    await expectLater(
      api.dio.get<dynamic>('https://evil.test/api/v1/'),
      throwsA(isA<DioException>()),
    );
    expect((api.dio.httpClientAdapter as FakeAdapter).requests, isEmpty);
  });
  test('DRF pagination retains opaque links and typed results', () {
    final page = PageResult<String>.fromJson({
      'count': 26,
      'next': 'https://studio.example/api/v1/proceedings/?page=2',
      'previous': null,
      'results': [
        {'id': 'opaque-uuid'},
      ],
    }, (json) => json['id'] as String);
    expect(page.count, 26);
    expect(page.next, contains('page=2'));
    expect(page.results, ['opaque-uuid']);
  });
  test('error envelope extracts safe field messages and support reference', () {
    final options = RequestOptions(path: 'auth/me/');
    final failure = ApiFailure.from(
      DioException(
        requestOptions: options,
        response: Response(
          requestOptions: options,
          statusCode: 400,
          data: {
            'error': {
              'code': 'validation_error',
              'message': 'Please correct the submitted fields.',
              'details': {
                'phone_number': [
                  'Ensure this field has no more than 30 characters.',
                ],
              },
              'request_id': 'trace-id',
            },
          },
        ),
      ),
    );
    expect(failure.fields['phone_number'], contains('30 characters'));
    expect(failure.requestId, 'trace-id');
    expect(failure.message, isNot(contains('400')));
  });
  test('permission failures do not destroy valid sessions', () async {
    final store = MemorySessionStore(testPair);
    final api = fakeApi(store: store, handler: (_) => rejected(403));
    addTearDown(api.dispose);
    await api.tokens.restore();
    await expectLater(
      api.dio.get<dynamic>('protected/'),
      throwsA(isA<DioException>()),
    );
    expect(store.value, isNotNull);
    expect((api.transport.httpClientAdapter as FakeAdapter).requests, isEmpty);
  });
  test(
    'form validation preserves passwords and checks relevant boundaries',
    () {
      expect(Validators.email(''), isNotNull);
      expect(Validators.email('invalid'), isNotNull);
      expect(Validators.email(' person@example.test '), isNull);
      expect(Validators.password(''), isNotNull);
      expect(Validators.password('  spaces are part of a password  '), isNull);
      expect(Validators.newPassword('short'), isNotNull);
      expect(Validators.newPassword('twelve-characters'), isNull);
    },
  );
}
