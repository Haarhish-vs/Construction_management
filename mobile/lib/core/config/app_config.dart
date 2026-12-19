/// Public, non-secret settings. Everything here is readable by anyone who has the APK.
/// Set with `--dart-define-from-file=<file>.env`; see `mobile/README.md`.
enum AppEnvironment { development, production }

class ConfigException implements Exception {
  const ConfigException(this.message);
  final String message;

  @override
  String toString() => message;
}

class AppConfig {
  const AppConfig._(this.environment, this.apiBaseUrl);

  static const String appName = 'RD Homes';

  /// The development machine, as seen from the Android emulator.
  static const String emulatorApiUrl = 'http://10.0.2.2:5000/api/v1';

  /// The deployed backend. Used by every production and release build unless `API_BASE_URL` says otherwise.
  static const String productionApiUrl = 'https://construction-management-ueo3.onrender.com/api/v1';

  final AppEnvironment environment;

  /// Without a trailing slash, for example `http://10.0.2.2:5000/api/v1`.
  final String apiBaseUrl;

  factory AppConfig.fromEnvironment() => AppConfig.parse(
    environment: const String.fromEnvironment('APP_ENV', defaultValue: 'development'),
    apiBaseUrl: const String.fromEnvironment('API_BASE_URL'),
    releaseBuild: const bool.fromEnvironment('dart.vm.product'),
  );

  factory AppConfig.parse({required String environment, required String apiBaseUrl, required bool releaseBuild}) {
    final env = AppEnvironment.values.asNameMap()[environment];
    if (env == null) {
      throw const ConfigException('APP_ENV must be "development" or "production".');
    }
    // No address given: a production or release build talks to the deployed server, a debug build to the emulator host.
    final given = apiBaseUrl.trim();
    final fallback = (releaseBuild || env == AppEnvironment.production) ? productionApiUrl : emulatorApiUrl;
    final url = (given.isEmpty ? fallback : given).replaceFirst(RegExp(r'/+$'), '');
    final uri = Uri.tryParse(url);
    if (uri == null ||
        !(uri.scheme == 'http' || uri.scheme == 'https') ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        !uri.path.endsWith('/api/v1')) {
      throw const ConfigException('API_BASE_URL must look like https://server.example/api/v1.');
    }
    // Sign-in details must never cross a network unencrypted in a build that is handed out.
    if ((releaseBuild || env == AppEnvironment.production) && uri.scheme != 'https') {
      throw const ConfigException('Release and production builds need an https API_BASE_URL.');
    }
    return AppConfig._(env, url);
  }
}
