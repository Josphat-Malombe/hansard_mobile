import 'dart:async';

import 'package:dio/dio.dart';

import '../errors/api_failure.dart';
import '../storage/session_store.dart';

class TokenManager {
  TokenManager(this.store, this.transport);
  final SessionStore store;
  final Dio transport;
  TokenPair? _pair;
  TokenPair? get pair => _pair;
  int _generation = 0;
  int get generation => _generation;
  Future<TokenPair>? _refreshing;
  Future<void> _writes = Future.value();
  void Function()? onInvalidSession;

  Future<void> _serialize(Future<void> Function() operation) {
    final next = _writes.then((_) => operation());
    _writes = next.catchError((Object _) {});
    return next;
  }

  Future<void> restore() async {
    final generation = _generation;
    final stored = await store.read();
    if (generation == _generation) _pair = stored;
  }

  Future<void> establish(TokenPair pair) async {
    final generation = ++_generation;
    _refreshing = null;
    await _serialize(() async {
      if (generation != _generation) throw ApiFailure.cancelled;
      await store.write(pair);
      if (generation != _generation) throw ApiFailure.cancelled;
      _pair = pair;
    });
  }

  Future<void> clear({bool invalid = false}) async {
    ++_generation;
    _pair = null;
    _refreshing = null;
    if (invalid) onInvalidSession?.call();
    await _serialize(store.clear);
  }

  Future<TokenPair> refresh(String failedAccess) {
    final current = _pair;
    if (current == null) return Future.error(ApiFailure.expired);
    // Late 401s sent before rotation reuse the new access token.
    if (current.access != failedAccess) return Future.value(current);
    return _refreshing ??= _rotate(current, _generation);
  }

  Future<TokenPair> _rotate(TokenPair previous, int generation) async {
    try {
      final response = await transport.post<Map<String, dynamic>>(
        'auth/refresh/',
        data: {'refresh': previous.refresh},
      );
      final rotated = TokenPair.fromJson(response.data!);
      if (generation != _generation) {
        // Logout may overtake rotation. Revoke the returned replacement too.
        unawaited(_revokeDetached(rotated));
        throw ApiFailure.cancelled;
      }
      await _serialize(() async {
        if (generation != _generation) throw ApiFailure.cancelled;
        await store.write(rotated);
        if (generation != _generation) throw ApiFailure.cancelled;
        _pair = rotated;
      });
      return rotated;
    } on DioException catch (error) {
      final status = error.response?.statusCode;
      if (generation == _generation &&
          (status == 400 || status == 401 || status == 403)) {
        await clear(invalid: true);
        throw ApiFailure.expired;
      }
      throw ApiFailure.from(error);
    } on FormatException {
      throw const ApiFailure(
        'The server returned an unexpected session response. Please try again.',
        temporary: true,
      );
    } finally {
      if (generation == _generation) _refreshing = null;
    }
  }

  Future<void> _revokeDetached(TokenPair pair) async {
    try {
      await transport.post<void>(
        'auth/logout/',
        data: {'refresh': pair.refresh},
        options: Options(headers: {'Authorization': 'Bearer ${pair.access}'}),
      );
    } on Object {
      /* Local state is already fenced and cleared. */
    }
  }
}
