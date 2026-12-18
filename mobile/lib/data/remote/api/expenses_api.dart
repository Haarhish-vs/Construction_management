import '../../../core/network/api_client.dart';
import '../../../features/expenses/expense_models.dart';

/// The expense endpoints. Reads are returned as sent, to be saved as they are; each is read once here so that a
/// malformed one is refused instead of saved. Every write carries an idempotency key made once per user action.
class ExpensesApi {
  const ExpensesApi(this._client);

  static const pageSize = 20;

  final ApiClient _client;

  Future<Object?> list(ExpenseQuery query, int page) async {
    final response = await _client.get(
      '/expenses',
      (data) {
        (data! as List).forEach(ExpenseRow.fromJson);
        return data;
      },
      query: {
        'page': page,
        'limit': pageSize,
        'status': query.status,
        if (query.search.isNotEmpty) 'search': query.search,
        'plotId': ?query.plotId,
        'categoryId': ?query.categoryId,
        'materialId': ?query.materialId,
        'from': ?query.from,
        'to': ?query.to,
      },
    );
    return {
      'items': response.data,
      'total': response.meta?['total'] ?? 0,
      'amount': response.meta?['amount'] ?? '0.00',
    };
  }

  Future<Object?> expense(String id) async => (await _client.get('/expenses/$id', _detail)).data;

  Future<Object?> summary(SummaryScope scope) async => (await _client.get('/expenses/summary', (data) {
    ExpenseSummary.fromJson(data);
    return data;
  }, query: {'plotId': ?scope.plotId, 'from': ?scope.from, 'to': ?scope.to})).data;

  Future<Object?> options() async => (await _client.get('/expenses/options', (data) {
    ExpenseOptions.fromJson(data);
    return data;
  })).data;

  Future<Object?> create(Map<String, Object?> body, String key) async =>
      (await _client.post('/expenses', _detail, body: body, idempotencyKey: key)).data;

  Future<Object?> update(String id, Map<String, Object?> body, String key) async =>
      (await _client.patch('/expenses/$id', _detail, body: body, idempotencyKey: key)).data;

  Future<Object?> post(String id, Map<String, Object?> body, String key) async =>
      (await _client.post('/expenses/$id/post', _detail, body: body, idempotencyKey: key)).data;

  Future<Object?> cancel(String id, String key) async =>
      (await _client.post('/expenses/$id/cancel', _detail, idempotencyKey: key)).data;

  Future<void> discard(String id) => _client.delete('/expenses/$id', (data) => data);

  static Object? _detail(Object? data) {
    ExpenseDetail.fromJson(data);
    return data;
  }
}
