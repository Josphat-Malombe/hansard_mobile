import 'package:flutter/foundation.dart';

class AppConfig {
  AppConfig({
    required String baseUrl,
    bool allowHttp = kDebugMode,
    this.timeout = const Duration(seconds: 25),
  }) : baseUri = Uri.parse(baseUrl) {
    if (!baseUri.hasAuthority ||
        baseUri.userInfo.isNotEmpty ||
        baseUri.hasQuery ||
        baseUri.hasFragment ||
        !baseUri.path.endsWith('/api/v1/') ||
        (baseUri.scheme != 'https' &&
            !(allowHttp && baseUri.scheme == 'http')) ||
        timeout.inMilliseconds <= 0) {
      throw const FormatException('Invalid API configuration');
    }
  }
  factory AppConfig.fromEnvironment() => AppConfig(
    baseUrl: const String.fromEnvironment(
      'API_BASE_URL',
      defaultValue: kDebugMode ? 'http://10.0.2' : '',
    ),
    allowHttp: kDebugMode ||
        const bool.fromEnvironment('ALLOW_HTTP', defaultValue: false),
    timeout: const Duration(
      seconds: int.fromEnvironment('API_TIMEOUT_SECONDS', defaultValue: 25),
    ),
  );

  final Uri baseUri;
  final Duration timeout;
  bool permits(Uri uri) =>
      uri.scheme == baseUri.scheme &&
      uri.host == baseUri.host &&
      uri.port == baseUri.port &&
      uri.userInfo.isEmpty &&
      uri.normalizePath().path.startsWith(baseUri.path);
}
