import 'package:construction_management/app/app_providers.dart';
import 'package:construction_management/core/config/app_config.dart';
import 'package:construction_management/core/errors/api_exception.dart';
import 'package:construction_management/core/network/connection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers.dart';

void main() {
  test('the providers the app really uses block a write to an unreachable server', () async {
    final container = ProviderContainer(
      overrides: [
        appConfigProvider.overrideWithValue(
          AppConfig.parse(environment: 'development', apiBaseUrl: 'http://127.0.0.1:1/api/v1', releaseBuild: false),
        ),
        tokenStorageProvider.overrideWithValue(MemoryTokens()),
        networkSourceProvider.overrideWithValue(FakeNetwork()),
        serverPingOverride,
      ],
    );
    addTearDown(container.dispose);
    final client = container.read(apiClientProvider);

    await expectLater(
      client.post('/expenses', (data) => data),
      throwsA(isA<ApiException>().having((e) => e.message, 'message', contains('Nothing was saved'))),
    );
    await expectLater(client.get('/expenses', (data) => data), throwsA(isA<ApiException>()));
    expect(container.read(connectionProvider), ConnectionStatus.serverUnreachable);
  });
}
