import 'package:dio/dio.dart';

import '../config/app_config.dart';
import '../errors/api_exception.dart';
import '../storage/token_storage.dart';
import 'auth_interceptor.dart';
import 'connection_interceptors.dart';

class ApiResponse<T> {
  const ApiResponse(this.data, [this.meta]);
  final T data;
  final Map<String, dynamic>? meta;
}

Dio createDio(
  AppConfig config,
  TokenStorage tokens, {
  required Future<bool> Function() canWrite,
  void Function()? onUnreachable,
  void Function()? onRejected,
}) =>
    Dio(
        BaseOptions(
          baseUrl: config.apiBaseUrl,
          connectTimeout: const Duration(seconds: 10),
          sendTimeout: const Duration(seconds: 20),
          receiveTimeout: const Duration(seconds: 20),
          headers: {'Accept': 'application/json'},
        ),
      )
      ..interceptors.addAll([
        WriteGuardInterceptor(canWrite),
        AuthInterceptor(tokens, onRejected: onRejected),
        if (onUnreachable != null) ReachabilityInterceptor(onUnreachable),
      ]);

/// The one way the app talks to the backend. Unwraps `{success, data, meta}` and throws [ApiException].
///
/// Nothing is retried automatically. A money write must be given an idempotency key, created once per user
/// action and reused if the user retries it.
class ApiClient {
  ApiClient(this._dio);

  final Dio _dio;

  Future<ApiResponse<T>> get<T>(String path, T Function(Object? data) parse, {Map<String, dynamic>? query}) =>
      _send('GET', path, parse, query: query);

  Future<ApiResponse<T>> post<T>(String path, T Function(Object? data) parse, {Object? body, String? idempotencyKey}) =>
      _send('POST', path, parse, body: body, idempotencyKey: idempotencyKey);

  Future<ApiResponse<T>> put<T>(String path, T Function(Object? data) parse, {Object? body, String? idempotencyKey}) =>
      _send('PUT', path, parse, body: body, idempotencyKey: idempotencyKey);

  Future<ApiResponse<T>> patch<T>(
    String path,
    T Function(Object? data) parse, {
    Object? body,
    String? idempotencyKey,
  }) => _send('PATCH', path, parse, body: body, idempotencyKey: idempotencyKey);

  Future<ApiResponse<T>> delete<T>(String path, T Function(Object? data) parse) => _send('DELETE', path, parse);

  Future<ApiResponse<T>> _send<T>(
    String method,
    String path,
    T Function(Object? data) parse, {
    Object? body,
    Map<String, dynamic>? query,
    String? idempotencyKey,
  }) async {
    const unexpected = ApiException(ApiFailure.badResponse, 'The server sent an unexpected reply.');
    final Response<dynamic> response;
    try {
      response = await _dio.request<dynamic>(
        path,
        data: body,
        queryParameters: query,
        options: Options(method: method, headers: {'Idempotency-Key': ?idempotencyKey}),
      );
    } on DioException catch (error) {
      final failure = ApiException.fromDio(error);
      // A write that was sent but not answered may have gone through.
      final unconfirmed =
          method != 'GET' &&
          error.error is! ApiException &&
          error.type != DioExceptionType.connectionTimeout &&
          (failure.kind == ApiFailure.network || failure.kind == ApiFailure.timeout);
      if (!unconfirmed) throw failure;
      throw ApiException(
        failure.kind,
        'The server did not confirm. It may have been saved: check the records before entering it again.',
      );
    }
    final envelope = response.data;
    if (envelope is! Map || envelope['success'] != true) throw unexpected;
    try {
      final meta = envelope['meta'];
      return ApiResponse(parse(envelope['data']), meta is Map ? meta.cast<String, dynamic>() : null);
    } catch (_) {
      throw unexpected;
    }
  }
}
