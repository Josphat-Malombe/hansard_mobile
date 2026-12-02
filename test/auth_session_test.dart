import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hansard_mobile/core/auth/auth_controller.dart';
import 'package:hansard_mobile/core/errors/api_failure.dart';

import 'support/fakes.dart';

class DelayedClearStore extends MemorySessionStore {
  DelayedClearStore() : super(testPair);
  final started = Completer<void>();
  final gate = Completer<void>();
  @override
  Future<void> clear() async {
    started.complete();
    await gate.future;
    await super.clear();
  }
}

void main() {
  test('a slow logout cannot replace a newly signed-in identity', () async {
    final store = DelayedClearStore();
    final remote = Completer<void>();
    final api = fakeApi(
      store: store,
      authHandler: (options) async {
        if (options.path == 'auth/logout/') {
          await remote.future;
          return jsonResponse(null, 204);
        }
        return jsonResponse(testPair.toJson());
      },
    );
    final auth = AuthController(api);
    addTearDown(() {
      auth.dispose();
      api.dispose();
    });
    await auth.restore();
    final logout = auth.logout();
    await store.started.future;
    final login = auth.login('person@example.test', 'fixture-password');
    store.gate.complete();
    await login;
    remote.complete();
    await logout;
    expect(auth.state.phase, SessionPhase.authenticated);
    expect(api.tokens.pair, isNotNull);
  });
  test('expired access on logout rotates only to revoke, without restoring local tokens', () async {
    var revoked = false;
    final store = MemorySessionStore(testPair);
    final api = fakeApi(
      store: store,
      authHandler: (options) {
        if (options.path == 'auth/refresh/') {
          return jsonResponse({
            'access': 'detached-access',
            'refresh': 'detached-refresh',
          });
        }
        if (options.headers['Authorization'] == 'Bearer fixture-access') {
          return rejected();
        }
        expect(options.data['refresh'], 'detached-refresh');
        revoked = true;
        return jsonResponse(null, 204);
      },
    );
    final auth = AuthController(api);
    addTearDown(() {
      auth.dispose();
      api.dispose();
    });
    await auth.restore();
    await auth.logout();
    expect(revoked, isTrue);
    expect(store.value, isNull);
    expect(store.writes, 0);
    expect(api.tokens.pair, isNull);
  });
  test(
    'failed secure deletion cannot restore a session before cleanup retry',
    () async {
      final store = MemorySessionStore(testPair)..failClear = true;
      final api = fakeApi(store: store);
      final auth = AuthController(api);
      addTearDown(() {
        auth.dispose();
        api.dispose();
      });
      await auth.restore();
      await auth.logout();
      expect(auth.state.phase, SessionPhase.unavailable);
      expect(auth.state.access, isNull);
      await auth.restore();
      expect(auth.state.phase, SessionPhase.unavailable);
      store.failClear = false;
      await auth.restore();
      expect(auth.state.phase, SessionPhase.signedOut);
      expect(store.value, isNull);
    },
  );
  test(
    'email login persists a pair and loads authoritative bootstrap',
    () async {
      final store = MemorySessionStore();
      final api = fakeApi(store: store);
      final auth = AuthController(api);
      addTearDown(() {
        auth.dispose();
        api.dispose();
      });
      await auth.login('  PERSON@example.test ', 'fixture-password');
      expect(auth.state.phase, SessionPhase.authenticated);
      expect(auth.state.access!.user.firstName, 'Amani');
      expect(store.value!.refresh, testPair.refresh);
      final login =
          (api.transport.httpClientAdapter as FakeAdapter).requests.single;
      expect(login.data['email'], 'person@example.test');
    },
  );
  test(
    'wrong password and disabled account have the same safe login error',
    () async {
      final api = fakeApi(authHandler: (_) => rejected());
      final auth = AuthController(api);
      addTearDown(() {
        auth.dispose();
        api.dispose();
      });
      await auth.login('person@example.test', 'wrong');
      expect(auth.state.phase, SessionPhase.signedOut);
      expect(
        auth.state.failure!.message,
        contains('Check your email and password'),
      );
      expect(api.tokens.pair, isNull);
    },
  );
  test(
    'restores a protected session without persisting profile data',
    () async {
      final store = MemorySessionStore(testPair);
      final api = fakeApi(store: store);
      final auth = AuthController(api);
      addTearDown(() {
        auth.dispose();
        api.dispose();
      });
      await auth.restore();
      expect(auth.state.phase, SessionPhase.authenticated);
      expect(store.writes, 0);
    },
  );
  test('no stored session goes to sign in without a network request', () async {
    final api = fakeApi();
    final auth = AuthController(api);
    addTearDown(() {
      auth.dispose();
      api.dispose();
    });
    await auth.restore();
    expect(auth.state.phase, SessionPhase.signedOut);
    expect((api.dio.httpClientAdapter as FakeAdapter).requests, isEmpty);
  });
  test(
    'temporary startup failure locks UI but retains credentials and retries',
    () async {
      var offline = true;
      final store = MemorySessionStore(testPair);
      final api = fakeApi(
        store: store,
        handler: (options) =>
            offline ? disconnected(options) : jsonResponse(bootstrapJson()),
      );
      final auth = AuthController(api);
      addTearDown(() {
        auth.dispose();
        api.dispose();
      });
      await auth.restore();
      expect(auth.state.phase, SessionPhase.unavailable);
      expect(auth.state.access, isNull);
      expect(store.value, isNotNull);
      offline = false;
      await auth.restore();
      expect(auth.state.phase, SessionPhase.authenticated);
    },
  );
  test(
    'rotates expired access, atomically stores pair, and replays once',
    () async {
      final store = MemorySessionStore(testPair);
      final api = fakeApi(
        store: store,
        handler: (options) =>
            options.headers['Authorization'] == 'Bearer fixture-access'
            ? rejected()
            : jsonResponse(bootstrapJson()),
        authHandler: (_) => jsonResponse({
          'access': 'rotated-access',
          'refresh': 'rotated-refresh',
        }),
      );
      final auth = AuthController(api);
      addTearDown(() {
        auth.dispose();
        api.dispose();
      });
      await auth.restore();
      expect(auth.state.phase, SessionPhase.authenticated);
      expect(store.value!.refresh, 'rotated-refresh');
      expect(store.writes, 1);
      expect((api.dio.httpClientAdapter as FakeAdapter).requests.length, 2);
    },
  );
  test('concurrent expired requests share one rotation', () async {
    var refreshes = 0;
    final gate = Completer<void>();
    final entered = Completer<void>();
    final api = fakeApi(
      store: MemorySessionStore(testPair),
      handler: (options) =>
          options.headers['Authorization'] == 'Bearer fixture-access'
          ? rejected()
          : jsonResponse({'ok': true}),
      authHandler: (_) async {
        refreshes++;
        if (!entered.isCompleted) entered.complete();
        await gate.future;
        return jsonResponse({'access': 'new', 'refresh': 'rotated'});
      },
    );
    addTearDown(api.dispose);
    await api.tokens.restore();
    final requests = List.generate(
      12,
      (_) => api.dio.get<dynamic>('protected/'),
    );
    await entered.future.timeout(const Duration(seconds: 10));
    expect(refreshes, 1);
    gate.complete();
    final results = await Future.wait(requests);
    expect(results.every((response) => response.statusCode == 200), isTrue);
    expect(refreshes, 1);
  });
  test('late 401 after rotation reuses the fresh pair', () async {
    var refreshes = 0;
    final late = Completer<ResponseBody>();
    final api = fakeApi(
      store: MemorySessionStore(testPair),
      handler: (options) {
        if (options.headers['Authorization'] != 'Bearer fixture-access') {
          return jsonResponse({'ok': true});
        }
        return options.path == 'late/' ? late.future : rejected();
      },
      authHandler: (_) {
        refreshes++;
        return jsonResponse({'access': 'new', 'refresh': 'rotated'});
      },
    );
    addTearDown(api.dispose);
    await api.tokens.restore();
    final waiting = api.dio.get<dynamic>('late/');
    await api.dio.get<dynamic>('first/');
    late.complete(rejected());
    await waiting;
    expect(refreshes, 1);
  });
  test(
    'invalid refresh clears credentials and emits signed-out state',
    () async {
      final store = MemorySessionStore(testPair);
      final api = fakeApi(
        store: store,
        handler: (_) => rejected(),
        authHandler: (_) => rejected(),
      );
      final auth = AuthController(api);
      addTearDown(() {
        auth.dispose();
        api.dispose();
      });
      await auth.restore();
      expect(auth.state.phase, SessionPhase.signedOut);
      expect(store.value, isNull);
      expect(
        (api.transport.httpClientAdapter as FakeAdapter).requests.length,
        1,
      );
    },
  );
  test(
    'network failure during rotation retains session for a later retry',
    () async {
      final store = MemorySessionStore(testPair);
      final api = fakeApi(
        store: store,
        handler: (_) => rejected(),
        authHandler: disconnected,
      );
      final auth = AuthController(api);
      addTearDown(() {
        auth.dispose();
        api.dispose();
      });
      await auth.restore();
      expect(auth.state.phase, SessionPhase.unavailable);
      expect(store.value, isNotNull);
      expect(auth.state.failure!.temporary, isTrue);
    },
  );
  test('rate-limited refresh does not sign user out', () async {
    final store = MemorySessionStore(testPair);
    final api = fakeApi(
      store: store,
      handler: (_) => rejected(),
      authHandler: (_) => rejected(429),
    );
    final auth = AuthController(api);
    addTearDown(() {
      auth.dispose();
      api.dispose();
    });
    await auth.restore();
    expect(auth.state.phase, SessionPhase.unavailable);
    expect(store.value, isNotNull);
  });
  test(
    'a rejected replay ends session without entering a refresh loop',
    () async {
      final store = MemorySessionStore(testPair);
      final api = fakeApi(
        store: store,
        handler: (_) => rejected(),
        authHandler: (_) =>
            jsonResponse({'access': 'new', 'refresh': 'rotated'}),
      );
      final auth = AuthController(api);
      addTearDown(() {
        auth.dispose();
        api.dispose();
      });
      await auth.restore();
      expect(store.value, isNull);
      expect(auth.state.phase, SessionPhase.signedOut);
      expect(
        (api.transport.httpClientAdapter as FakeAdapter).requests.length,
        1,
      );
    },
  );
  test(
    'logout clears identity and credentials and requests server revocation',
    () async {
      final store = MemorySessionStore(testPair);
      final api = fakeApi(store: store);
      final auth = AuthController(api);
      addTearDown(() {
        auth.dispose();
        api.dispose();
      });
      await auth.restore();
      await auth.logout();
      expect(store.value, isNull);
      expect(auth.state.access, isNull);
      expect(auth.state.phase, SessionPhase.signedOut);
      final logout =
          (api.transport.httpClientAdapter as FakeAdapter).requests.single;
      expect(logout.path, 'auth/logout/');
      expect(logout.data['refresh'], testPair.refresh);
    },
  );
  test('offline logout clears local state and reports unconfirmed remote revocation', () async {
    final store = MemorySessionStore(testPair);
    final api = fakeApi(store: store, authHandler: disconnected);
    final auth = AuthController(api);
    addTearDown(() {
      auth.dispose();
      api.dispose();
    });
    await auth.restore();
    await auth.logout();
    expect(store.value, isNull);
    expect(auth.state.access, isNull);
    expect(auth.state.notice, contains('could not be confirmed'));
  });
  test(
    'logout fences an in-flight refresh so it cannot restore credentials',
    () async {
      final response = Completer<ResponseBody>();
      final store = MemorySessionStore(testPair);
      final api = fakeApi(store: store, authHandler: (_) => response.future);
      addTearDown(api.dispose);
      await api.tokens.restore();
      final refresh = api.tokens.refresh(testPair.access);
      final assertion = expectLater(refresh, throwsA(isA<ApiFailure>()));
      await Future<void>.delayed(const Duration(milliseconds: 10));
      await api.tokens.clear();
      response.complete(jsonResponse({'access': 'new', 'refresh': 'rotated'}));
      await assertion;
      expect(api.tokens.pair, isNull);
      expect(store.value, isNull);
    },
  );
  test('cancelled request is not replayed after refresh', () async {
    final gate = Completer<void>();
    final api = fakeApi(
      store: MemorySessionStore(testPair),
      handler: (_) => rejected(),
      authHandler: (_) async {
        await gate.future;
        return jsonResponse({'access': 'new', 'refresh': 'rotated'});
      },
    );
    addTearDown(api.dispose);
    await api.tokens.restore();
    final cancel = CancelToken();
    final request = api.dio.get<dynamic>('protected/', cancelToken: cancel);
    final assertion = expectLater(request, throwsA(isA<DioException>()));
    await Future<void>.delayed(const Duration(milliseconds: 10));
    cancel.cancel();
    gate.complete();
    await assertion;
    expect((api.dio.httpClientAdapter as FakeAdapter).requests.length, 1);
  });
  test(
    'password change uses supported fields and clears the revoked session',
    () async {
      final store = MemorySessionStore(testPair);
      final api = fakeApi(
        store: store,
        handler: (options) => options.path == 'auth/change-password/'
            ? jsonResponse(null, 204)
            : jsonResponse(bootstrapJson()),
      );
      final auth = AuthController(api);
      addTearDown(() {
        auth.dispose();
        api.dispose();
      });
      await auth.restore();
      await auth.changePassword('old-fixture', 'new-fixture-password');
      expect(auth.state.phase, SessionPhase.signedOut);
      expect(store.value, isNull);
      expect(auth.state.notice, contains('Password updated'));
    },
  );
  test('profile update sends only the three writable fields', () async {
    final api = fakeApi(
      store: MemorySessionStore(testPair),
      handler: (options) {
        if (options.method == 'PATCH') {
          expect((options.data as Map).keys.toSet(), {
            'first_name',
            'last_name',
            'phone_number',
          });
          return jsonResponse({
            ...profileJson(),
            'first_name': options.data['first_name'],
          });
        }
        return jsonResponse(bootstrapJson());
      },
    );
    final auth = AuthController(api);
    addTearDown(() {
      auth.dispose();
      api.dispose();
    });
    await auth.restore();
    await auth.updateProfile(
      firstName: '  Updated ',
      lastName: 'Otieno',
      phoneNumber: '',
    );
    expect(auth.state.access!.user.firstName, 'Updated');
  });
}
