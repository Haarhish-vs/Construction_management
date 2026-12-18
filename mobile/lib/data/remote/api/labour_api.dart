import '../../../core/network/api_client.dart';
import '../../../features/labour/labour_models.dart';

/// The labour endpoints. Reads are returned as sent, to be saved as they are; each is read once here so that a
/// malformed one is refused instead of saved. Every money write carries an idempotency key made once per user action.
class LabourApi {
  const LabourApi(this._client);

  static const pageSize = 20;

  /// The most workers or open days one form can show. The server allows up to 100 per request.
  static const formLimit = 100;

  final ApiClient _client;

  // ---- summaries -----------------------------------------------------------------------------

  Future<Object?> summary(LabourScope scope) async => (await _client.get('/labour/summary', (data) {
    LabourSummary.fromJson(data);
    return data;
  }, query: {'plotId': ?scope.plotId, 'from': ?scope.from, 'to': ?scope.to})).data;

  Future<Object?> wages(WageQuery query, int page) async {
    final response = await _client.get(
      '/labour/wages',
      (data) {
        (data! as List).forEach(WageRow.fromJson);
        return data;
      },
      query: {
        'by': query.by,
        'page': page,
        'limit': pageSize,
        'plotId': ?query.plotId,
        'from': ?query.from,
        'to': ?query.to,
      },
    );
    return {'items': response.data, 'total': response.meta?['total'] ?? 0};
  }

  // ---- workers -------------------------------------------------------------------------------

  Future<Object?> workers(WorkerQuery query, int page, {int limit = pageSize}) async {
    final response = await _client.get(
      '/labour/workers',
      (data) {
        (data! as List).forEach(Worker.fromJson);
        return data;
      },
      query: {
        'page': page,
        'limit': limit,
        'status': query.status,
        if (query.search.isNotEmpty) 'search': query.search,
        'plotId': ?query.plotId,
        if (query.owed) 'wages': 'owed',
        if (query.owed) 'sort': 'unpaid',
      },
    );
    return {
      'items': response.data,
      'total': response.meta?['total'] ?? 0,
      'unpaid': response.meta?['unpaid'] ?? '0.00',
    };
  }

  /// Workers who can still be moved to another plot: nobody has marked them present or absent yet.
  Future<Object?> movableWorkers(String search) async {
    final response = await _client.get('/labour/workers', (data) {
      (data! as List).forEach(Worker.fromJson);
      return data;
    }, query: {'limit': formLimit, 'attendance': 'none', if (search.isNotEmpty) 'search': search});
    return {'items': response.data, 'total': response.meta?['total'] ?? 0, 'unpaid': '0.00'};
  }

  Future<Object?> worker(String id) async => (await _client.get('/labour/workers/$id', _worker)).data;

  Future<Object?> createWorker(Map<String, Object?> body) async =>
      (await _client.post('/labour/workers', _worker, body: body)).data;

  Future<Object?> updateWorker(String id, Map<String, Object?> body) async =>
      (await _client.patch('/labour/workers/$id', _worker, body: body)).data;

  Future<Object?> attendance(String workerId, String state, int page) async {
    final response = await _client.get('/labour/workers/$workerId/attendance', (data) {
      (data! as List).forEach(AttendanceRow.fromJson);
      return data;
    }, query: {'page': page, 'limit': pageSize, 'status': 'all', 'state': state});
    return {'items': response.data, 'total': response.meta?['total'] ?? 0, 'totals': response.meta?['totals']};
  }

  Future<Object?> owed(String workerId) async => (await _client.get('/labour/workers/$workerId/owed', (data) {
    WorkerOwed.fromJson(data);
    return data;
  })).data;

  // ---- days ----------------------------------------------------------------------------------

  Future<Object?> days(DayQuery query, int page) async {
    final response = await _client.get(
      '/labour/days',
      (data) {
        (data! as List).forEach(LabourDayRow.fromJson);
        return data;
      },
      query: {
        'page': page,
        'limit': pageSize,
        'status': query.status,
        'plotId': ?query.plotId,
        'from': ?query.from,
        'to': ?query.to,
      },
    );
    return {
      'items': response.data,
      'total': response.meta?['total'] ?? 0,
      'wages': response.meta?['wages'] ?? '0.00',
      'paid': response.meta?['paid'] ?? '0.00',
    };
  }

  Future<Object?> day(String id) async => (await _client.get('/labour/days/$id', _day)).data;

  Future<Object?> createDay(Map<String, Object?> body, String key) async =>
      (await _client.post('/labour/days', _day, body: body, idempotencyKey: key)).data;

  Future<Object?> updateDay(String id, Map<String, Object?> body, String key) async =>
      (await _client.put('/labour/days/$id', _day, body: body, idempotencyKey: key)).data;

  Future<Object?> postDay(String id, Map<String, Object?> body, String key) async =>
      (await _client.post('/labour/days/$id/post', _day, body: body, idempotencyKey: key)).data;

  Future<Object?> cancelDay(String id, String key) async =>
      (await _client.post('/labour/days/$id/cancel', _day, idempotencyKey: key)).data;

  Future<void> discardDay(String id) async {
    await _client.delete('/labour/days/$id', (data) => data);
  }

  // ---- wage payments -------------------------------------------------------------------------

  Future<Object?> payments(WagePaymentQuery query, int page) async {
    final response = await _client.get(
      '/labour/payments',
      (data) {
        (data! as List).forEach(WagePaymentRow.fromJson);
        return data;
      },
      query: {
        'page': page,
        'limit': pageSize,
        'status': query.status,
        'workerId': ?query.workerId,
        'plotId': ?query.plotId,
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

  Future<Object?> payment(String id) async => (await _client.get('/labour/payments/$id', _payment)).data;

  Future<Object?> pay(Map<String, Object?> body, String key) async =>
      (await _client.post('/labour/payments', _payment, body: body, idempotencyKey: key)).data;

  Future<Object?> cancelPayment(String id, String key) async =>
      (await _client.post('/labour/payments/$id/cancel', _payment, idempotencyKey: key)).data;

  static Object? _worker(Object? data) {
    Worker.fromJson(data);
    return data;
  }

  static Object? _day(Object? data) {
    LabourDay.fromJson(data);
    return data;
  }

  static Object? _payment(Object? data) {
    WagePaymentDetail.fromJson(data);
    return data;
  }
}
