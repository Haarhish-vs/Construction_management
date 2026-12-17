import 'package:dio/dio.dart';

import '../storage/token_storage.dart';

/// Sends the stored token, and forgets it when the server says it is no longer valid.
/// Going back to the sign-in screen is added by the login module.
class AuthInterceptor extends Interceptor {
  AuthInterceptor(this._tokens);

  final TokenStorage _tokens;

  @override
  Future<void> onRequest(RequestOptions options, RequestInterceptorHandler handler) async {
    try {
      final token = await _tokens.read();
      if (token != null) options.headers['Authorization'] = 'Bearer $token';
    } catch (_) {
      // An unreadable token is the same as none: the server answers 401.
    }
    handler.next(options);
  }

  @override
  Future<void> onError(DioException err, ErrorInterceptorHandler handler) async {
    if (err.response?.statusCode == 401) {
      try {
        await _tokens.clear();
      } catch (_) {
        // The original error matters more.
      }
    }
    handler.next(err);
  }
}
