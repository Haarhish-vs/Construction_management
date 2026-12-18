import '../../../core/network/api_client.dart';
import '../../../features/dashboard/dashboard_models.dart';

/// The dashboard endpoints. Replies are returned as sent, to be saved as they are; each is read once here so
/// that a malformed one is refused instead of saved.
class DashboardApi {
  const DashboardApi(this._client);

  static const pageSize = 20;

  final ApiClient _client;

  Future<Object?> overview(Period period) async => (await _client.get('/dashboard', (data) {
    Overview.fromJson(data);
    return data;
  }, query: period.query)).data;

  Future<Object?> transactions(Period period, int page) =>
      _page('/dashboard/transactions', {...period.query, 'page': page, 'limit': pageSize}, Transaction.fromJson);

  Future<Object?> upcoming(int page) =>
      _page('/dashboard/upcoming', {'page': page, 'limit': pageSize}, Upcoming.fromJson);

  Future<Object?> _page(String path, Map<String, dynamic> query, Object Function(Object?) item) async {
    final response = await _client.get(path, (data) {
      (data! as List).forEach(item);
      return data;
    }, query: query);
    return {'items': response.data, 'total': response.meta?['total'] ?? 0};
  }
}
