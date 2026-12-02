import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class TokenPair {
  const TokenPair(this.access, this.refresh);
  final String access;
  final String refresh;
  factory TokenPair.fromJson(Map<String, dynamic> json) {
    final access = json['access'];
    final refresh = json['refresh'];
    if (access is! String ||
        access.isEmpty ||
        refresh is! String ||
        refresh.isEmpty) {
      throw const FormatException('Invalid token pair');
    }
    return TokenPair(access, refresh);
  }
  Map<String, String> toJson() => {'access': access, 'refresh': refresh};
  @override
  String toString() => 'TokenPair(<redacted>)';
}

abstract interface class SessionStore {
  Future<TokenPair?> read();
  Future<void> write(TokenPair pair);
  Future<void> clear();
}

class SecureSessionStore implements SessionStore {
  const SecureSessionStore(this.serverId);
  final String serverId;
  String get _key => 'hansard.session.v1.${Uri.encodeComponent(serverId)}';
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false),
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.first_unlock_this_device,
    ),
  );
  @override
  Future<TokenPair?> read() async {
    final value = await _storage.read(key: _key);
    if (value == null) return null;
    try {
      return TokenPair.fromJson(jsonDecode(value) as Map<String, dynamic>);
    } on Object {
      await clear();
      return null;
    }
  }

  // One protected value prevents a partially persisted rotated pair.
  @override
  Future<void> write(TokenPair pair) =>
      _storage.write(key: _key, value: jsonEncode(pair.toJson()));
  @override
  Future<void> clear() => _storage.delete(key: _key);
}
