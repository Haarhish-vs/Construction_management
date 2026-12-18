import '../../../core/network/api_client.dart';
import '../../../features/schedules/schedule_models.dart';

/// The schedules endpoints. Reads are returned as sent, to be saved as they are; each is read once here so that a
/// malformed one is refused instead of saved. Writes need the server and are never queued.
class SchedulesApi {
  const SchedulesApi(this._client);

  static const pageSize = 20;

  final ApiClient _client;

  Future<Object?> list(ScheduleQuery query, int page, {int limit = pageSize}) async {
    final response = await _client.get(
      '/schedules',
      (data) {
        (data! as List).forEach(ScheduleItem.fromJson);
        return data;
      },
      query: {
        'page': page,
        'limit': limit,
        'view': query.view,
        if (query.search.isNotEmpty) 'search': query.search,
        'kind': ?query.kind,
        'plotId': ?query.plotId,
        'priority': ?query.priority,
      },
    );
    return {'items': response.data, 'total': response.meta?['total'] ?? 0};
  }

  Future<Object?> summary() async => (await _client.get('/schedules/summary', (data) {
    ScheduleSummary.fromJson(data);
    return data;
  })).data;

  /// Every date in [from] to [to] (YYYY-MM-DD, at most 93 days) with something on it, repeats included.
  Future<Object?> occurrences(String from, String to) async => (await _client.get('/schedules/occurrences', (data) {
    (data! as List).forEach(ScheduleItem.fromJson);
    return data;
  }, query: {'from': from, 'to': to})).data;

  Future<Object?> item(String id) async => (await _client.get('/schedules/$id', _item)).data;

  Future<Object?> create(Map<String, Object?> body) async => (await _client.post('/schedules', _item, body: body)).data;

  Future<Object?> createSupplierReminder(Map<String, Object?> body) async =>
      (await _client.post('/schedules/supplier-reminders', _item, body: body)).data;

  Future<Object?> update(String id, Map<String, Object?> body) async =>
      (await _client.patch('/schedules/$id', _item, body: body)).data;

  Future<Object?> reschedule(String id, Map<String, Object?> body) async =>
      (await _client.post('/schedules/$id/reschedule', _item, body: body)).data;

  Future<Object?> complete(String id) async => (await _client.post('/schedules/$id/complete', _item)).data;

  Future<Object?> cancel(String id) async => (await _client.post('/schedules/$id/cancel', _item)).data;

  static Object? _item(Object? data) {
    ScheduleItem.fromJson(data);
    return data;
  }
}
