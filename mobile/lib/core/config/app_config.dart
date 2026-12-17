/// Public, non-secret settings. Everything here is readable by anyone who has the APK.
class AppConfig {
  static const String apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://10.0.2.2:5000/api/v1',
  );

  static const String appName = 'RD Construction Management';
}
