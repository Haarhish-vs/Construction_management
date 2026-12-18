import '../../../core/network/api_client.dart';
import '../../../features/customers/customer_models.dart';

/// The customer endpoints. Reads are returned as sent, to be saved as they are; each is read once here
/// so that a malformed one is refused instead of saved.
class CustomersApi {
  const CustomersApi(this._client);

  static const pageSize = 20;

  final ApiClient _client;

  Future<Object?> list(CustomerQuery query, int page) async {
    final response = await _client.get(
      '/customers',
      (data) {
        (data! as List).forEach(Customer.fromJson);
        return data;
      },
      query: {
        'page': page,
        'limit': pageSize,
        'status': query.status,
        if (query.search.isNotEmpty) 'search': query.search,
      },
    );
    return {'items': response.data, 'total': response.meta?['total'] ?? 0};
  }

  Future<Object?> customer(String id) async => (await _client.get('/customers/$id', _detail)).data;

  Future<Object?> create(Map<String, Object?> body) async =>
      (await _client.post('/customers', _detail, body: body)).data;

  Future<Object?> update(String id, Map<String, Object?> body) async =>
      (await _client.patch('/customers/$id', _detail, body: body)).data;

  Future<Object?> linkPlot(String id, String plotId) async =>
      (await _client.post('/customers/$id/plots', _detail, body: {'plotId': plotId})).data;

  Future<Object?> unlinkPlot(String id, String plotId, String newCustomerId) async =>
      (await _client.post('/customers/$id/plots/$plotId/unlink', _detail, body: {'newCustomerId': newCustomerId})).data;

  static Object? _detail(Object? data) {
    CustomerDetail.fromJson(data);
    return data;
  }
}
