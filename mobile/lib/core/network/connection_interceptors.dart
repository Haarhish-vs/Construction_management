import 'package:dio/dio.dart';

import '../errors/api_exception.dart';

/// Refuses every write while the server cannot be reached. The request is dropped, never kept for later.
class WriteGuardInterceptor extends Interceptor {
  WriteGuardInterceptor(this._canWrite);

  final Future<bool> Function() _canWrite;

  static const blocked = ApiException(ApiFailure.network, 'You are offline. Nothing was saved. Connect and try again.');

  @override
  Future<void> onRequest(RequestOptions options, RequestInterceptorHandler handler) async {
    if (options.method == 'GET' || options.method == 'HEAD' || await _canWrite()) return handler.next(options);
    handler.reject(DioException(requestOptions: options, type: DioExceptionType.cancel, error: blocked));
  }
}

/// Lets ordinary requests show that the connection has dropped, without waiting for the next check.
class ReachabilityInterceptor extends Interceptor {
  ReachabilityInterceptor(this._onFailure);

  final void Function() _onFailure;

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    final status = err.response?.statusCode;
    if (err.type != DioExceptionType.cancel && (status == null || status == 502 || status == 503 || status == 504)) {
      _onFailure();
    }
    handler.next(err);
  }
}
