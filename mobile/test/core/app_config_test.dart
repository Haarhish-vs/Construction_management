import 'package:construction_management/core/config/app_config.dart';
import 'package:flutter_test/flutter_test.dart';

AppConfig parse(String url, {String env = 'development', bool release = false}) =>
    AppConfig.parse(environment: env, apiBaseUrl: url, releaseBuild: release);

void main() {
  final refused = throwsA(isA<ConfigException>());

  test('defaults to the emulator address', () {
    expect(AppConfig.fromEnvironment().apiBaseUrl, 'http://10.0.2.2:5000/api/v1');
  });

  test('accepts a LAN address in development and drops a trailing slash', () {
    expect(parse('http://192.168.1.20:5000/api/v1/').apiBaseUrl, 'http://192.168.1.20:5000/api/v1');
  });

  test('production and release builds need https', () {
    expect(
      parse('https://api.example.com/api/v1', env: 'production', release: true).environment,
      AppEnvironment.production,
    );
    expect(() => parse('http://192.168.1.20:5000/api/v1', env: 'production'), refused);
    expect(() => parse('http://10.0.2.2:5000/api/v1', release: true), refused);
  });

  test('refuses malformed settings', () {
    for (final url in [
      '',
      'localhost:5000/api/v1',
      'ftp://host/api/v1',
      'http://host:5000',
      'https://user:secret@host/api/v1',
      'https://host/api/v1?key=1',
    ]) {
      expect(() => parse(url), refused, reason: url);
    }
    expect(() => parse(AppConfig.emulatorApiUrl, env: 'staging'), refused);
  });
}
