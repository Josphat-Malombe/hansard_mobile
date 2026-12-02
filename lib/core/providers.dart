import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api/api_client.dart';
import 'auth/auth_controller.dart';
import 'config/app_config.dart';
import 'storage/session_store.dart';

final configProvider = Provider<AppConfig>(
  (ref) => AppConfig.fromEnvironment(),
);
final sessionStoreProvider = Provider<SessionStore>(
  (ref) => SecureSessionStore(ref.watch(configProvider).baseUri.toString()),
);
final apiProvider = Provider<ApiClient>((ref) {
  final client = ApiClient(
    ref.watch(configProvider),
    ref.watch(sessionStoreProvider),
  );
  ref.onDispose(client.dispose);
  return client;
});
final authProvider = Provider<AuthController>((ref) {
  final controller = AuthController(ref.watch(apiProvider));
  ref.onDispose(controller.dispose);
  unawaited(controller.restore());
  return controller;
});
final sessionProvider = StreamProvider<SessionState>((ref) async* {
  final controller = ref.watch(authProvider);
  yield controller.state;
  yield* controller.changes;
});

final themePreferenceProvider = NotifierProvider<ThemePreference, ThemeMode>(
  ThemePreference.new,
);

class ThemePreference extends Notifier<ThemeMode> {
  late final _preferences = SharedPreferencesAsync();
  bool _changed = false;
  @override
  ThemeMode build() {
    unawaited(_load());
    return ThemeMode.system;
  }

  Future<void> _load() async {
    try {
      final stored = await _preferences.getString('appearance');
      if (!_changed && ref.mounted) {
        state = ThemeMode.values.firstWhere(
          (mode) => mode.name == stored,
          orElse: () => ThemeMode.system,
        );
      }
    } on Object {
      /* Appearance storage never blocks access to the app. */
    }
  }

  Future<bool> select(ThemeMode mode) async {
    _changed = true;
    state = mode;
    try {
      await _preferences.setString('appearance', mode.name);
      return true;
    } on Object {
      return false;
    }
  }
}
