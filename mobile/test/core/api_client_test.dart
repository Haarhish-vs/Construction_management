import 'package:construction_management/core/errors/api_exception.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers.dart';

Future<ApiException> failure(Future<Object?> call) async {
  try {
    await call;
  } on ApiException catch (error) {
    return error;
  }
  fail('no ApiException');
}

void main() {
  test('unwraps the envelope and calls the versioned address', () async {
    final (client, adapter, _) = fakeClient(
      (_) => json({
        'success': true,
        'data': {'status': 'ok'},
        'meta': {'page': 1},
      }),
    );
    final response = await client.get('/health', (data) => (data as Map)['status'] as String);
    expect(response.data, 'ok');
    expect(response.meta, {'page': 1});
    expect(adapter.requests.single.uri.toString(), 'http://10.0.2.2:5000/api/v1/health');
    expect(adapter.requests.single.headers.containsKey('Authorization'), isFalse);
    expect(adapter.requests.single.connectTimeout, const Duration(seconds: 10));
  });

  test('sends the token and the idempotency key', () async {
    final (client, adapter, tokens) = fakeClient((_) => json({'success': true, 'data': null}, 201));
    tokens.token = 'abc';
    await client.post('/money-in', (_) => null, body: {'amount': '10.00'}, idempotencyKey: 'key-12345678');
    expect(adapter.requests.single.headers['Authorization'], 'Bearer abc');
    expect(adapter.requests.single.headers['Idempotency-Key'], 'key-12345678');
  });

  test("passes on the backend's error code, message and fields", () async {
    final (client, _, _) = fakeClient(
      (_) => json({
        'success': false,
        'error': {
          'code': 'VALIDATION_ERROR',
          'message': 'The request is not valid',
          'details': [
            {'field': 'body.amount', 'message': 'must be more than zero'},
          ],
        },
        'requestId': 'req-1',
      }, 400),
    );
    final error = await failure(client.get('/x', (data) => data));
    expect(error.kind, ApiFailure.server);
    expect((error.status, error.code, error.requestId), (400, 'VALIDATION_ERROR', 'req-1'));
    expect(error.details.single.field, 'body.amount');
  });

  test('forgets the token on 401 only', () async {
    var status = 403;
    final (client, _, tokens) = fakeClient((_) => json({'success': false}, status));
    tokens.token = 'abc';
    await failure(client.get('/x', (data) => data));
    expect(tokens.token, 'abc');
    status = 401;
    await failure(client.get('/x', (data) => data));
    expect(tokens.token, isNull);
  });

  test('turns transport problems into plain messages', () async {
    for (final (type, kind) in [
      (DioExceptionType.connectionTimeout, ApiFailure.timeout),
      (DioExceptionType.receiveTimeout, ApiFailure.timeout),
      (DioExceptionType.connectionError, ApiFailure.network),
    ]) {
      final (client, _, _) = fakeClient((request) => throw DioException(requestOptions: request, type: type));
      final error = await failure(client.get('/x', (data) => data));
      expect(error.kind, kind, reason: type.name);
      expect(error.message, isNot(contains('10.0.2.2')));
    }
  });

  test('refuses replies that are not the envelope', () async {
    for (final body in <Object>[
      {'status': 'ok'},
      {'success': true, 'data': 'not a map'},
    ]) {
      final (client, _, _) = fakeClient((_) => json(body));
      final error = await failure(client.get('/x', (data) => data as Map));
      expect(error.kind, ApiFailure.badResponse);
    }
  });
}
