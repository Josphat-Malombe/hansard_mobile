import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';

import '../auth/token_manager.dart';
import '../config/app_config.dart';
import '../errors/api_failure.dart';
import '../storage/session_store.dart';

class ApiClient {
  ApiClient(
    AppConfig config,
    SessionStore store, {
    HttpClientAdapter? adapter,
    HttpClientAdapter? authAdapter,
  }) {
    Dio make() => Dio(
      BaseOptions(
        baseUrl: config.baseUri.toString(),
        connectTimeout: config.timeout,
        receiveTimeout: config.timeout,
        sendTimeout: config.timeout,
        followRedirects: false,
        headers: {'Accept': 'application/json'},
      ),
    );
    transport = make();
    dio = make();
    if (adapter != null) dio.httpClientAdapter = adapter;
    if (authAdapter != null) transport.httpClientAdapter = authAdapter;
    tokens = TokenManager(store, transport);
    void validate(RequestOptions options, RequestInterceptorHandler handler) {
      if (!config.permits(options.uri)) {
        handler.reject(
          DioException(
            requestOptions: options,
            error: const ApiFailure(
              'The requested server address is not permitted.',
            ),
          ),
        );
      } else {
        handler.next(options);
      }
    }

    transport.interceptors.add(InterceptorsWrapper(onRequest: validate));
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          if (!config.permits(options.uri)) {
            validate(options, handler);
            return;
          }
          final pair = tokens.pair;
          if (pair == null) {
            handler.reject(
              DioException(requestOptions: options, error: ApiFailure.expired),
            );
            return;
          }
          options.headers['Authorization'] = 'Bearer ${pair.access}';
          options.extra['session_generation'] = tokens.generation;
          options.extra['sent_access'] = pair.access;
          handler.next(options);
        },
        onResponse: (response, handler) {
          if (response.requestOptions.extra['session_generation'] !=
              tokens.generation) {
            handler.reject(
              DioException(
                requestOptions: response.requestOptions,
                error: ApiFailure.cancelled,
              ),
            );
          } else {
            handler.next(response);
          }
        },
        onError: (error, handler) async {
          final options = error.requestOptions;
          if (options.extra['session_generation'] != tokens.generation) {
            handler.next(error);
            return;
          }
          if (error.response?.statusCode != 401) {
            handler.next(error);
            return;
          }
          if (options.extra['replayed'] == true) {
            try {
              await tokens.clear(invalid: true);
            } on Object {
              handler.reject(
                DioException(
                  requestOptions: options,
                  error: const ApiFailure(
                    'Your session has ended. Saved credentials could not be removed. Please retry signing out.',
                  ),
                ),
              );
              return;
            }
            handler.reject(
              DioException(requestOptions: options, error: ApiFailure.expired),
            );
            return;
          }
          try {
            await tokens.refresh(options.extra['sent_access'] as String);
            if (options.extra['session_generation'] != tokens.generation ||
                options.cancelToken?.isCancelled == true) {
              throw ApiFailure.cancelled;
            }
            final factory = options.extra['body_factory'];
            Object? data = options.data;
            if (factory is Object Function()) {
              data = factory();
            } else if (data is FormData) {
              data = data.clone();
            } else if (data is Stream) {
              throw const ApiFailure('Please retry this upload.');
            }
            final response = await dio.fetch<dynamic>(
              options.copyWith(
                data: data,
                extra: {...options.extra, 'replayed': true},
              ),
            );
            handler.resolve(response);
          } on Object catch (failure) {
            handler.reject(
              DioException(
                requestOptions: options,
                error: ApiFailure.from(failure),
              ),
            );
          }
        },
      ),
    );
  }
  late final Dio dio;
  late final Dio transport;
  late final TokenManager tokens;
  Future<Response<T>> upload<T>(
    String path,
    FormData Function() body, {
    CancelToken? cancelToken,
    ProgressCallback? onProgress,
  }) => dio.post<T>(
    path,
    data: body(),
    options: Options(extra: {'body_factory': body}),
    cancelToken: cancelToken,
    onSendProgress: onProgress,
  );

  /// Streams to a caller-owned private temporary path; no external redirect.
  Future<void> download(
    String path,
    String privatePath, {
    CancelToken? cancelToken,
    ProgressCallback? onProgress,
  }) async {
    try {
      await dio.download(
        path,
        privatePath,
        cancelToken: cancelToken,
        onReceiveProgress: onProgress,
        deleteOnError: true,
      );
    } on Object {
      final file = File(privatePath);
      if (await file.exists()) await file.delete();
      rethrow;
    }
  }

  void dispose() {
    dio.close(force: true);
    transport.close(force: true);
  }
}
