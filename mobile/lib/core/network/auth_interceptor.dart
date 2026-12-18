import 'package:dio/dio.dart';

import '../storage/token_storage.dart';

/// Sends the stored token, and forgets it when the server says it is no longer valid.
class AuthInterceptor extends Interceptor {
  AuthInterceptor(this._tokens, {this.onRejected});

  final TokenStorage _tokens;
  final void Function()? onRejected;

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
    // Only for the token in use: a wrong password is also a 401, and an old request may answer late.
    final sent = err.requestOptions.headers['Authorization'];
    if (err.response?.statusCode == 401 && sent != null) {
      try {
        if (sent == 'Bearer ${await _tokens.read()}') {
          await _tokens.clear();
          onRejected?.call();
        }
      } catch (_) {
        // The original error matters more.
      }
    }
    handler.next(err);
  }
}
