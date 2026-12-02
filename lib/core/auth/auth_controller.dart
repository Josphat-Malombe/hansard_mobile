import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../api/api_client.dart';
import '../errors/api_failure.dart';
import '../storage/session_store.dart';
import 'user_profile.dart';

enum SessionPhase { starting, signedOut, signingIn, authenticated, unavailable }

class SessionState {
  const SessionState(this.phase, {this.access, this.failure, this.notice});
  final SessionPhase phase;
  final WorkspaceAccess? access;
  final ApiFailure? failure;
  final String? notice;
}

class AuthController extends ChangeNotifier {
  AuthController(this.api) {
    api.tokens.onInvalidSession = _expired;
  }
  final ApiClient api;
  SessionState _state = const SessionState(SessionPhase.starting);
  SessionState get state => _state;
  final _changes = StreamController<SessionState>.broadcast();
  Stream<SessionState> get changes => _changes.stream;
  int _operation = 0;
  CancelToken _cancel = CancelToken();
  bool _disposed = false;
  bool _mustClear = false;

  void _set(SessionState value) {
    if (_disposed) return;
    _state = value;
    _changes.add(value);
    notifyListeners();
  }

  void _expired() {
    ++_operation;
    _cancel = CancelToken();
    _set(
      const SessionState(
        SessionPhase.signedOut,
        notice: 'Your session has ended. Sign in to continue.',
      ),
    );
  }

  Future<void> restore() async {
    final operation = ++_operation;
    _set(const SessionState(SessionPhase.starting));
    try {
      if (_mustClear) {
        await api.tokens.clear();
        _mustClear = false;
        if (operation != _operation) return;
        _set(const SessionState(SessionPhase.signedOut));
        return;
      }
      await api.tokens.restore();
      if (operation != _operation) return;
      if (api.tokens.pair == null) {
        _set(const SessionState(SessionPhase.signedOut));
        return;
      }
      await _loadWorkspace(operation);
    } on Object catch (error) {
      if (operation == _operation) {
        _set(
          SessionState(
            SessionPhase.unavailable,
            failure: ApiFailure.from(error),
          ),
        );
      }
    }
  }

  Future<void> login(String email, String password) async {
    if (_state.phase == SessionPhase.signingIn) return;
    final operation = ++_operation;
    _set(const SessionState(SessionPhase.signingIn));
    var accepted = false;
    try {
      final result = await api.transport.post<Map<String, dynamic>>(
        'auth/login/',
        data: {'email': email.trim().toLowerCase(), 'password': password},
        cancelToken: _cancel,
      );
      if (operation != _operation) return;
      final pair = TokenPair.fromJson(result.data!);
      await api.tokens.establish(pair);
      accepted = true;
      if (operation == _operation) await _loadWorkspace(operation);
    } on Object catch (error) {
      if (operation != _operation) return;
      _set(
        SessionState(
          accepted ? SessionPhase.unavailable : SessionPhase.signedOut,
          failure: ApiFailure.from(error, login: true),
        ),
      );
    }
  }

  Future<void> _loadWorkspace(int operation) async {
    final result = await api.dio.get<Map<String, dynamic>>(
      'bootstrap/',
      cancelToken: _cancel,
    );
    final access = WorkspaceAccess.fromJson(result.data!);
    if (operation != _operation) return;
    if (!access.user.active) {
      await api.tokens.clear(invalid: true);
      return;
    }
    _set(SessionState(SessionPhase.authenticated, access: access));
  }

  Future<void> refreshWorkspace() async {
    final operation = _operation;
    try {
      await _loadWorkspace(operation);
    } on Object catch (error) {
      if (operation == _operation) throw ApiFailure.from(error);
    }
  }

  Future<UserProfile> currentUser() async {
    final operation = _operation;
    try {
      final response = await api.dio.get<Map<String, dynamic>>(
        'auth/me/',
        cancelToken: _cancel,
      );
      final user = UserProfile.fromJson(response.data!);
      if (operation != _operation || _state.access == null) {
        throw ApiFailure.cancelled;
      }
      _set(
        SessionState(
          SessionPhase.authenticated,
          access: _state.access!.withUser(user),
        ),
      );
      return user;
    } on Object catch (error) {
      throw ApiFailure.from(error);
    }
  }

  Future<void> updateProfile({
    required String firstName,
    required String lastName,
    required String phoneNumber,
  }) async {
    final operation = _operation;
    try {
      final response = await api.dio.patch<Map<String, dynamic>>(
        'auth/me/',
        data: {
          'first_name': firstName.trim(),
          'last_name': lastName.trim(),
          'phone_number': phoneNumber.trim(),
        },
        cancelToken: _cancel,
      );
      if (operation == _operation && _state.access != null) {
        _set(
          SessionState(
            SessionPhase.authenticated,
            access: _state.access!.withUser(
              UserProfile.fromJson(response.data!),
            ),
          ),
        );
      }
    } on Object catch (error) {
      throw ApiFailure.from(error);
    }
  }

  Future<void> changePassword(String current, String password) async {
    final operation = _operation;
    try {
      await api.dio.post<void>(
        'auth/change-password/',
        data: {'current_password': current, 'new_password': password},
        cancelToken: _cancel,
      );
      if (operation != _operation) return;
      ++_operation;
      _mustClear = true;
      try {
        await api.tokens.clear();
        _mustClear = false;
      } on Object {
        _set(
          const SessionState(
            SessionPhase.unavailable,
            failure: ApiFailure(
              'Password updated. The saved session could not be removed. Retry to finish signing out.',
            ),
          ),
        );
        return;
      }
      _set(
        const SessionState(
          SessionPhase.signedOut,
          notice: 'Password updated. Sign in with your new password.',
        ),
      );
    } on Object catch (error) {
      throw ApiFailure.from(error);
    }
  }

  Future<void> logout() async {
    final operation = ++_operation;
    _cancel.cancel();
    _cancel = CancelToken();
    final pair = api.tokens.pair;
    // Immediately hide protected state and fence all outstanding responses.
    _set(const SessionState(SessionPhase.signedOut));
    _mustClear = true;
    try {
      await api.tokens.clear();
      _mustClear = false;
    } on Object {
      if (operation == _operation) {
        _set(
          const SessionState(
            SessionPhase.unavailable,
            failure: ApiFailure(
              'The secure session could not be removed. Retry signing out.',
            ),
          ),
        );
      }
      return;
    }
    if (pair == null) return;
    try {
      await _revoke(pair).timeout(const Duration(seconds: 8));
      if (operation == _operation) {
        _set(
          const SessionState(
            SessionPhase.signedOut,
            notice: 'You have been signed out securely.',
          ),
        );
      }
    } on Object {
      if (operation == _operation) {
        _set(
          const SessionState(
            SessionPhase.signedOut,
            notice: 'Signed out on this device. Server revocation could not be confirmed; the server session will expire automatically.',
          ),
        );
      }
    }
  }

  Future<void> _revoke(TokenPair pair) async {
    Future<void> send(TokenPair current) => api.transport.post<void>(
      'auth/logout/',
      data: {'refresh': current.refresh},
      options: Options(
        headers: {'Authorization': 'Bearer ${current.access}'},
        receiveTimeout: const Duration(seconds: 6),
      ),
    );
    try {
      await send(pair);
    } on DioException catch (error) {
      if (error.response?.statusCode != 401) rethrow;
      // Expired access must not prevent revocation of an otherwise valid refresh.
      // This pair is detached: it is never restored to memory or secure storage.
      final response = await api.transport.post<Map<String, dynamic>>(
        'auth/refresh/',
        data: {'refresh': pair.refresh},
      );
      await send(TokenPair.fromJson(response.data!));
    }
  }

  @override
  void dispose() {
    _disposed = true;
    api.tokens.onInvalidSession = null;
    _cancel.cancel();
    unawaited(_changes.close());
    super.dispose();
  }
}
