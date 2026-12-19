import 'package:construction_management/core/config/app_config.dart';
import 'package:flutter_test/flutter_test.dart';

AppConfig parse(String url, {String env = 'development', bool release = false}) =>
    AppConfig.parse(environment: env, apiBaseUrl: url, releaseBuild: release);

void main() {
  final refused = throwsA(isA<ConfigException>());

  test('defaults to the emulator address', () {
    expect(AppConfig.fromEnvironment().apiBaseUrl, 'http://10.0.2.2:5000/api/v1');
  });

  test('a production or release build with no address uses the deployed server', () {
    const render = 'https://construction-management-ueo3.onrender.com/api/v1';
    expect(AppConfig.productionApiUrl, render);
    expect(parse('', env: 'production').apiBaseUrl, render);
    expect(parse('', release: true).apiBaseUrl, render);
    expect(parse('   ', env: 'production', release: true).apiBaseUrl, render);
    expect(parse('', env: 'production').environment, AppEnvironment.production);
  });

  test('the deployed address is https, and no production setting can reach localhost or plain http', () {
    final uri = Uri.parse(AppConfig.productionApiUrl);
    expect(uri.scheme, 'https');
    expect(uri.host, 'construction-management-ueo3.onrender.com');
    expect(uri.path, '/api/v1');
    for (final (env, release) in [('production', false), ('production', true), ('development', true)]) {
      final url = parse('', env: env, release: release).apiBaseUrl;
      expect(url, startsWith('https://'));
      expect(url, isNot(contains('localhost')));
      expect(url, isNot(contains('127.0.0.1')));
      expect(url, isNot(contains('10.0.2.2')));
    }
    for (final plain in [
      'http://localhost:5000/api/v1',
      'http://127.0.0.1:5000/api/v1',
      'http://10.0.2.2:5000/api/v1',
    ]) {
      expect(() => parse(plain, env: 'production'), refused, reason: plain);
      expect(() => parse(plain, release: true), refused, reason: plain);
    }
  });

  test('development keeps the emulator address and any LAN address', () {
    expect(parse('').apiBaseUrl, AppConfig.emulatorApiUrl);
    expect(parse('http://10.72.33.75:5000/api/v1').apiBaseUrl, 'http://10.72.33.75:5000/api/v1');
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
