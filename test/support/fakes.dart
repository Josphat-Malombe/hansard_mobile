import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:hansard_mobile/core/api/api_client.dart';
import 'package:hansard_mobile/core/config/app_config.dart';
import 'package:hansard_mobile/core/providers.dart';
import 'package:hansard_mobile/core/storage/session_store.dart';

class MemorySessionStore implements SessionStore {
  MemorySessionStore([this.value]);
  TokenPair? value;
  int writes = 0;
  bool failClear = false;
  @override
  Future<TokenPair?> read() async => value;
  @override
  Future<void> write(TokenPair pair) async {
    value = pair;
    writes++;
  }

  @override
  Future<void> clear() async {
    if (failClear) throw StateError('storage unavailable');
    value = null;
  }
}

typedef RequestHandler = FutureOr<ResponseBody> Function(
  RequestOptions options,
);

class FakeAdapter implements HttpClientAdapter {
  FakeAdapter(this.handler);
  final RequestHandler handler;
  final requests = <RequestOptions>[];
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return await handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody jsonResponse(
  Object? data, [
  int status = 200,
  Map<String, List<String>>? headers,
]) => ResponseBody.fromString(
  data == null ? '' : jsonEncode(data),
  status,
  headers: {
    Headers.contentTypeHeader: ['application/json'],
    ...?headers,
  },
);
ResponseBody rejected([int status = 401]) => jsonResponse({
  'error': {
    'code': 'token_not_valid',
    'message': 'Invalid token',
    'details': {},
    'request_id': 'test-reference',
  },
}, status);
Never disconnected(RequestOptions options) => throw DioException(
  requestOptions: options,
  type: DioExceptionType.connectionError,
);
const testPair = TokenPair('fixture-access', 'fixture-refresh');
Map<String, dynamic> profileJson({
  List<String>? permissions,
  List<String>? groups,
}) => {
  'id': '8a8e18d1-b83b-4f59-a32d-57d8a29ae3dd',
  'email': 'person@example.test',
  'first_name': 'Amani',
  'last_name': 'Otieno',
  'phone_number': '',
  'staff_number': null,
  'is_active': true,
  'groups': groups ?? ['Custom reporting team'],
  'permissions':
      permissions ??
      [
        'proceedings.report_proceeding',
        'proceedings.view_proceeding',
        'proceedings.view_reporterassignment',
        'recordings.view_recording',
        'transcription.view_transcriptionjob',
        'editorial.view_workingtranscript',
        'reports.view_reportexport',
      ],
};
Map<String, dynamic> bootstrapJson({Map<String, dynamic>? user}) => {
  'api_version': '1.0.0',
  'user': user ?? profileJson(),
  'effective_sections': ['reporter'],
  'capabilities': {
    'create_proceeding': true,
    'review': false,
    'compile': false,
    'approve': false,
    'publish': false,
  },
  'explicit_sensitive_permissions': [],
};
ApiClient fakeApi({
  MemorySessionStore? store,
  RequestHandler? handler,
  RequestHandler? authHandler,
}) => ApiClient(
  AppConfig(baseUrl: 'https://studio.example.test/api/v1/'),
  store ?? MemorySessionStore(),
  adapter: FakeAdapter(
    handler ??
        (options) => options.path == 'auth/me/'
            ? jsonResponse(profileJson())
            : jsonResponse(bootstrapJson()),
  ),
  authAdapter: FakeAdapter(
    authHandler ??
        (options) => options.path == 'auth/logout/'
            ? jsonResponse(null, 204)
            : jsonResponse(testPair.toJson()),
  ),
);

class TestThemePreference extends ThemePreference {
  TestThemePreference([this.mode = ThemeMode.light]);
  final ThemeMode mode;
  @override
  ThemeMode build() => mode;
  @override
  Future<bool> select(ThemeMode mode) async {
    state = mode;
    return true;
  }
}
