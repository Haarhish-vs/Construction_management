import '../../../core/network/api_client.dart';

class HealthApi {
  const HealthApi(this._client);

  final ApiClient _client;

  /// Throws `ApiException` unless the server answers and reports "ok".
  Future<void> server() => _ok('/health');

  Future<void> database() => _ok('/health/database');

  Future<void> _ok(String path) => _client.get(path, (data) {
    if ((data as Map)['status'] != 'ok') throw const FormatException();
  });
}
