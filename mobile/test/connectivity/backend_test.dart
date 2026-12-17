// Talks to a running backend. Skipped unless an address is given:
//   flutter test test/connectivity --dart-define=CONNECT_URL=http://127.0.0.1:5000/api/v1
import 'package:construction_management/core/config/app_config.dart';
import 'package:construction_management/core/errors/api_exception.dart';
import 'package:construction_management/core/network/api_client.dart';
import 'package:construction_management/data/remote/api/health_api.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers.dart';

void main() {
  const url = String.fromEnvironment('CONNECT_URL');
  final skip = url.isEmpty ? 'CONNECT_URL not set' : false;

  ApiClient client(String base) => ApiClient(
    createDio(
      AppConfig.parse(environment: 'development', apiBaseUrl: base, releaseBuild: false),
      MemoryTokens(),
      canWrite: () async => true,
    ),
  );

  test('server and database health', () async {
    final api = HealthApi(client(url));
    await api.server();
    await api.database();
  }, skip: skip);

  test('a real 404 arrives in the error shape', () async {
    await expectLater(
      client(url).get('/nothing', (data) => data),
      throwsA(isA<ApiException>().having((e) => (e.status, e.code), 'status and code', (404, 'NOT_FOUND'))),
    );
  }, skip: skip);

  test('a server that is not there is reported, not thrown raw', () async {
    await expectLater(HealthApi(client('http://127.0.0.1:1/api/v1')).server(), throwsA(isA<ApiException>()));
  }, skip: skip);
}
