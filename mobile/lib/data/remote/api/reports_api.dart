import '../../../core/network/api_client.dart';
import '../../../features/reports/report_models.dart';

/// The report endpoints that nothing else calculates. Every other report reads the endpoint that owns its figures
/// (expense summary, labour, suppliers, plots, schedules). Reads only.
class ReportsApi {
  const ReportsApi(this._client);

  static const pageSize = 30;

  final ApiClient _client;

  Future<Object?> series(String by, String? plotId, String? from, String? to) async =>
      (await _client.get('/reports/expenses/series', (data) {
        ExpenseSeries.fromJson(data);
        return data;
      }, query: {'by': by, 'plotId': ?plotId, 'from': ?from, 'to': ?to})).data;

  Future<Object?> reconciliation(String? from, String? to) async =>
      (await _client.get('/reports/reconciliation', (data) {
        Reconciliation.fromJson(data);
        return data;
      }, query: {'from': ?from, 'to': ?to})).data;

  Future<Object?> accounts(String? from, String? to) async => (await _client.get('/reports/accounts', (data) {
    AccountsReport.fromJson(data);
    return data;
  }, query: {'from': ?from, 'to': ?to})).data;

  /// One page of an account's entries. The page carries the total so "load more" knows when to stop.
  Future<Object?> statement(String id, String? from, String? to, int page) async {
    final response = await _client.get('/reports/accounts/$id/statement', (data) {
      Statement.fromJson(data, 0);
      return data;
    }, query: {'page': page, 'limit': pageSize, 'from': ?from, 'to': ?to});
    return {...(response.data! as Map).cast<String, dynamic>(), 'total': response.meta?['total'] ?? 0};
  }
}
