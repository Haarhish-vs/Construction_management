// The app's own providers, client and interceptors against a running backend and its real database.
// Skipped unless given:  --dart-define=CONNECT_URL=… --dart-define=TEST_EMAIL=… --dart-define=TEST_PASSWORD=…
// Use a test admin on a test database, never the real one.
import 'package:construction_management/app/app_providers.dart';
import 'package:construction_management/core/config/app_config.dart';
import 'package:construction_management/core/errors/api_exception.dart';
import 'package:construction_management/core/network/connection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers.dart';

void main() {
  const url = String.fromEnvironment('CONNECT_URL');
  const email = String.fromEnvironment('TEST_EMAIL');
  const password = String.fromEnvironment('TEST_PASSWORD');
  final skip = url.isEmpty || password.isEmpty ? 'no test backend and admin given' : false;

  test('sign in, authenticated requests and sign out', () async {
    final tokens = MemoryTokens();
    final container = ProviderContainer(
      overrides: [
        appConfigProvider.overrideWithValue(
          AppConfig.parse(environment: 'development', apiBaseUrl: url, releaseBuild: false),
        ),
        tokenStorageProvider.overrideWithValue(tokens),
        networkSourceProvider.overrideWithValue(FakeNetwork()),
        serverPingOverride,
      ],
    );
    addTearDown(container.dispose);
    final api = container.read(authApiProvider);
    Matcher refused(int status) => throwsA(isA<ApiException>().having((e) => e.status, 'status', status));

    await expectLater(api.me(), refused(401));
    await expectLater(api.login(email, '$password-wrong'), refused(401));
    await expectLater(api.login('not-an-email', password), refused(400));

    final result = await api.login(email, password);
    expect(result.admin.email, email);
    tokens.token = result.token;
    expect((await api.me()).email, email);

    await api.logout();
    await expectLater(api.me(), refused(401));
    expect(tokens.token, isNull, reason: 'the refused token is forgotten');
    expect(container.read(sessionRejectedProvider), 1);
  }, skip: skip);
}
