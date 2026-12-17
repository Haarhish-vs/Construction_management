import 'package:dio/dio.dart';

enum ApiFailure { network, timeout, server, badResponse, cancelled }

class FieldError {
  const FieldError(this.field, this.message);
  final String field;
  final String message;
}

/// The only error the UI sees from the API. [message] is safe to show to the user.
class ApiException implements Exception {
  const ApiException(this.kind, this.message, {this.code, this.status, this.details = const [], this.requestId});

  final ApiFailure kind;
  final String message;

  /// The backend's error code, such as `RULE_VIOLATION`. See `docs/api_documentation.md`.
  final String? code;
  final int? status;
  final List<FieldError> details;
  final String? requestId;

  factory ApiException.fromDio(DioException error) {
    // Raised inside the app, for example by the offline write guard.
    if (error.error case final ApiException own) return own;
    switch (error.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
        return const ApiException(ApiFailure.timeout, 'The server took too long to answer. Please try again.');
      case DioExceptionType.badCertificate:
        return const ApiException(ApiFailure.network, 'A secure connection to the server could not be made.');
      case DioExceptionType.cancel:
        return const ApiException(ApiFailure.cancelled, 'The request was cancelled.');
      case DioExceptionType.badResponse:
        return _fromResponse(error.response);
      default:
        return const ApiException(ApiFailure.network, 'Cannot reach the server. Check your internet connection.');
    }
  }

  static ApiException _fromResponse(Response<dynamic>? response) {
    final body = response?.data;
    final error = body is Map ? body['error'] : null;
    final details = error is Map ? error['details'] : null;
    return ApiException(
      ApiFailure.server,
      error is Map && error['message'] is String ? error['message'] as String : 'Something went wrong on the server.',
      code: error is Map && error['code'] is String ? error['code'] as String : null,
      status: response?.statusCode,
      requestId: body is Map && body['requestId'] is String ? body['requestId'] as String : null,
      details: [
        if (details is List)
          for (final item in details)
            if (item is Map) FieldError('${item['field']}', '${item['message']}'),
      ],
    );
  }

  @override
  String toString() => 'ApiException(${kind.name}, $status, $code): $message';
}
