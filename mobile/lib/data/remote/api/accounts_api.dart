import '../../../core/network/api_client.dart';
import '../../../features/accounts/account_models.dart';

/// The accounts endpoints. Reads are returned as sent, to be saved as they are. Every write needs the server and an
/// idempotency key, and is never queued.
class AccountsApi {
  const AccountsApi(this._client);

  final ApiClient _client;

  Future<Object?> list(String status) async {
    final response = await _client.get('/accounts', (data) {
      (data! as List).forEach(FinanceAccount.fromJson);
      return data;
    }, query: {'status': status});
    return {
      'items': response.data,
      'balance': response.meta?['balance'] ?? '0.00',
      'activeBalance': response.meta?['activeBalance'] ?? '0.00',
    };
  }

  Future<Object?> detail(String id) async => (await _client.get('/accounts/$id', _account)).data;

  Future<Object?> create(Map<String, Object?> body) async =>
      (await _client.post('/accounts', _account, body: body)).data;

  Future<Object?> update(String id, Map<String, Object?> body) async =>
      (await _client.patch('/accounts/$id', _account, body: body)).data;

  Future<void> moneyIn(Map<String, Object?> body, String key) async =>
      _client.post('/accounts/money-in', (data) => data, body: body, idempotencyKey: key);

  Future<void> transfer(Map<String, Object?> body, String key) async =>
      _client.post('/accounts/transfers', (data) => data, body: body, idempotencyKey: key);

  Future<void> adjust(Map<String, Object?> body, String key) async =>
      _client.post('/accounts/adjustments', (data) => data, body: body, idempotencyKey: key);

  Future<void> cancel(String transactionId, String key) async =>
      _client.post('/accounts/transactions/$transactionId/cancel', (data) => data, idempotencyKey: key);

  static Object? _account(Object? data) {
    FinanceAccount.fromJson(data);
    return data;
  }
}
