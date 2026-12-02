import 'package:dio/dio.dart';

import '../errors/api_failure.dart';

/// Only a location issued by the configured authenticated backend may select
/// storage. Its short-lived URL stays in memory and receives no API credentials.
class PrivateResponse {
  PrivateResponse(this.response, this.anonymous);
  final Response<ResponseBody> response;
  final Dio? anonymous;
  void close() => anonymous?.close(force: true);
}

Future<PrivateResponse> openPrivateStream(
  Dio authenticated,
  String path, {
  required CancelToken cancel,
  Map<String, Object> headers = const {},
  Dio Function()? anonymousTransport,
}) async {
  Dio? anonymous;
  try {
    var response = await authenticated.get<ResponseBody>(
      path,
      cancelToken: cancel,
      options: Options(
        responseType: ResponseType.stream,
        headers: headers,
        followRedirects: false,
        validateStatus: (status) =>
            status != null &&
            ((status >= 200 && status < 300) ||
                const [302, 303, 307, 308].contains(status)),
      ),
    );
    if (const [302, 303, 307, 308].contains(response.statusCode)) {
      final uri = Uri.tryParse(response.headers.value('location') ?? '');
      await response.data?.stream.drain<void>();
      if (uri == null ||
          uri.scheme != 'https' ||
          uri.host.isEmpty ||
          uri.userInfo.isNotEmpty ||
          uri.hasFragment) {
        throw const ApiFailure(
          'The server returned an invalid private delivery address.',
        );
      }
      anonymous =
          anonymousTransport?.call() ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 25),
              receiveTimeout: const Duration(seconds: 60),
              sendTimeout: const Duration(seconds: 25),
              followRedirects: false,
            ),
          );
      response = await anonymous.get<ResponseBody>(
        uri.toString(),
        cancelToken: cancel,
        options: Options(
          responseType: ResponseType.stream,
          followRedirects: false,
          headers: headers,
        ),
      );
    }
    return PrivateResponse(response, anonymous);
  } on Object {
    anonymous?.close(force: true);
    rethrow;
  }
}
