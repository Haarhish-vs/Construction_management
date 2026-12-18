import '../../../core/network/api_client.dart';
import '../../../features/suppliers/supplier_models.dart';

/// The supplier and payment endpoints. Reads are returned as sent, to be saved as they are; each is read once here
/// so that a malformed one is refused instead of saved. Every payment write carries an idempotency key made once per
/// user action.
class SuppliersApi {
  const SuppliersApi(this._client);

  static const pageSize = 20;

  /// The most open bills one payment form can show. The server allows up to 100 per request.
  static const openBillLimit = 100;

  final ApiClient _client;

  Future<Object?> list(SupplierQuery query, int page) async {
    final response = await _client.get(
      '/suppliers',
      (data) {
        (data! as List).forEach(Supplier.fromJson);
        return data;
      },
      query: {
        'page': page,
        'limit': pageSize,
        'status': query.status,
        if (query.search.isNotEmpty) 'search': query.search,
        if (query.owing) 'owing': 'true',
        if (query.owing) 'sort': 'outstanding',
      },
    );
    return {
      'items': response.data,
      'total': response.meta?['total'] ?? 0,
      'due': response.meta?['due'] ?? '0.00',
      'owing': response.meta?['owing'] ?? 0,
    };
  }

  Future<Object?> supplier(String id) async => (await _client.get('/suppliers/$id', _supplier)).data;

  Future<Object?> create(Map<String, Object?> body) async =>
      (await _client.post('/suppliers', _supplier, body: body)).data;

  Future<Object?> update(String id, Map<String, Object?> body) async =>
      (await _client.patch('/suppliers/$id', _supplier, body: body)).data;

  Future<Object?> bills(String id, String state, int page, {int limit = pageSize}) async {
    final response = await _client.get('/suppliers/$id/bills', (data) {
      (data! as List).forEach(SupplierBill.fromJson);
      return data;
    }, query: {'page': page, 'limit': limit, 'state': state});
    return {
      'items': response.data,
      'total': response.meta?['total'] ?? 0,
      'outstanding': response.meta?['outstanding'] ?? '0.00',
    };
  }

  Future<Object?> supplierPayments(String id, int page) async =>
      _payments('/suppliers/$id/payments', {'page': page, 'limit': pageSize, 'status': 'all'});

  Future<Object?> payments(PaymentQuery query, int page) => _payments('/payments', {
    'page': page,
    'limit': pageSize,
    'status': query.status,
    if (query.search.isNotEmpty) 'search': query.search,
    'supplierId': ?query.supplierId,
    'from': ?query.from,
    'to': ?query.to,
  });

  Future<Object?> _payments(String path, Map<String, Object?> query) async {
    final response = await _client.get(path, (data) {
      (data! as List).forEach(PaymentRow.fromJson);
      return data;
    }, query: query);
    return {
      'items': response.data,
      'total': response.meta?['total'] ?? 0,
      'amount': response.meta?['amount'] ?? '0.00',
    };
  }

  Future<Object?> payment(String id) async => (await _client.get('/payments/$id', _payment)).data;

  Future<Object?> pay(Map<String, Object?> body, String key) async =>
      (await _client.post('/payments', _payment, body: body, idempotencyKey: key)).data;

  Future<Object?> cancelPayment(String id, String key) async =>
      (await _client.post('/payments/$id/cancel', _payment, idempotencyKey: key)).data;

  static Object? _supplier(Object? data) {
    Supplier.fromJson(data);
    return data;
  }

  static Object? _payment(Object? data) {
    PaymentDetail.fromJson(data);
    return data;
  }
}
