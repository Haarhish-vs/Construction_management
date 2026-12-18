import 'package:construction_management/core/network/api_client.dart';
import 'package:construction_management/features/auth/auth_controller.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers.dart';

void main() {
  test('only a refusal of the token in use ends the session', () async {
    var rejected = 0;
    final tokens = MemoryTokens();
    final adapter = FakeAdapter((request) {
      // A new sign-in happened while this request was out.
      if (request.path == '/slow') tokens.token = 'new';
      return json({'success': false}, 401);
    });
    final dio = createDio(testConfig, tokens, canWrite: () async => true, onRejected: () => rejected++)
      ..httpClientAdapter = adapter;
    Future<void> call(String path) => ApiClient(dio).get(path, (d) => d).then((_) {}, onError: (_) {});

    await call('/wrong-password');
    expect(rejected, 0, reason: 'no token was sent');
    tokens.token = 'old';
    await call('/slow');
    expect((rejected, tokens.token), (0, 'new'));
    await call('/x');
    expect((rejected, tokens.token), (1, null));
  });

  test('reads the expiry of a token', () {
    final now = DateTime.now();
    expect(isTokenExpired(testToken(), now), isFalse);
    expect(isTokenExpired(testToken(const Duration(seconds: -1)), now), isTrue);
    for (final bad in ['', 'abc', 'a.b.c', 'a.e30.c']) {
      expect(isTokenExpired(bad, now), isTrue, reason: bad);
    }
  });
}
