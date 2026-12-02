import 'package:dio/dio.dart';

class ApiFailure implements Exception {
  const ApiFailure(
    this.message, {
    this.fields = const {},
    this.status,
    this.code,
    this.requestId,
    this.retryAfter,
    this.temporary = false,
    this.details = const {},
  });
  final String message;
  final Map<String, String> fields;
  final int? status;
  final String? code;
  final String? requestId;
  final String? retryAfter;
  final bool temporary;
  final Map<String, dynamic> details;
  static const expired = ApiFailure(
    'Your session has ended. Sign in to continue.',
    code: 'session_ended',
  );
  static const cancelled = ApiFailure(
    'The request was cancelled.',
    code: 'cancelled',
  );

  factory ApiFailure.from(Object error, {bool login = false}) {
    if (error is ApiFailure) return error;
    if (error is! DioException) {
      return const ApiFailure(
        'We could not complete that action. Please try again.',
      );
    }
    if (error.error is ApiFailure) return error.error! as ApiFailure;
    switch (error.type) {
      case DioExceptionType.cancel:
        return cancelled;
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
        return const ApiFailure(
          'The connection took too long. Please try again.',
          temporary: true,
        );
      case DioExceptionType.connectionError:
        return const ApiFailure(
          'Unable to reach Hansard Studio. Check your connection and try again.',
          temporary: true,
        );
      case DioExceptionType.badCertificate:
        return const ApiFailure(
          'A secure connection could not be established. Contact your administrator.',
        );
      default:
        break;
    }
    final status = error.response?.statusCode;
    final data = error.response?.data;
    final envelope = data is Map && data['error'] is Map
        ? data['error'] as Map
        : const {};
    final details = envelope['details'];
    final fields = <String, String>{};
    if (details is Map) {
      for (final entry in details.entries) {
        if (entry.key == 'detail' || entry.key == 'code') continue;
        final value = entry.value;
        if (value is List) {
          fields[entry.key.toString()] = value.whereType<String>().join(' ');
        } else if (value is String) {
          fields[entry.key.toString()] = value;
        }
      }
    }
    final message = switch (status) {
      400 when fields.isNotEmpty => 'Please check the highlighted fields.',
      400 => 'Please check the information you entered.',
      401 when login => 'Unable to sign in. Check your email and password, or contact your administrator.',
      401 => expired.message,
      403 => 'You do not have permission to perform this action. Your access may have changed.',
      404 => 'This item is unavailable or you no longer have access to it.',
      409 => 'This item has changed. Refresh it before trying again.',
      413 => 'This file or request is too large.',
      429 => 'Too many attempts. Please wait before trying again.',
      final int s when s >= 500 =>
        'Hansard Studio is temporarily unavailable. Please try again shortly.',
      _ => 'The request could not be completed. Please try again.',
    };
    return ApiFailure(
      message,
      fields: fields,
      status: status,
      code: envelope['code'] as String?,
      requestId: envelope['request_id'] as String?,
      retryAfter: error.response?.headers.value('retry-after'),
      temporary: status == 429 || (status != null && status >= 500),
      details: details is Map ? Map<String, dynamic>.from(details) : const {},
    );
  }
  @override
  String toString() => 'ApiFailure($code)';
}
