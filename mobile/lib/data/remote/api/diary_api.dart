import '../../../core/network/api_client.dart';
import '../../../features/diary/diary_models.dart';

/// The construction diary endpoints. Reads are returned as sent, to be saved as they are; each is read once here so
/// that a malformed one is refused instead of saved. Writes need the server and are never queued.
class DiaryApi {
  const DiaryApi(this._client);

  static const pageSize = 20;

  final ApiClient _client;

  Future<Object?> list(DiaryQuery query, int page, {int limit = pageSize}) async {
    final response = await _client.get(
      '/diary',
      (data) {
        (data! as List).forEach(DiaryEntry.fromJson);
        return data;
      },
      query: {
        'page': page,
        'limit': limit,
        if (query.search.isNotEmpty) 'search': query.search,
        'plotId': ?query.plotId,
        'from': ?query.from,
        'to': ?query.to,
      },
    );
    return {'items': response.data, 'total': response.meta?['total'] ?? 0};
  }

  Future<Object?> entry(String id) async => (await _client.get('/diary/$id', _entry)).data;

  Future<Object?> create(Map<String, Object?> body) async => (await _client.post('/diary', _entry, body: body)).data;

  Future<Object?> update(String id, Map<String, Object?> body) async =>
      (await _client.patch('/diary/$id', _entry, body: body)).data;

  Future<void> delete(String id) async {
    await _client.delete('/diary/$id', (data) => data);
  }

  static Object? _entry(Object? data) {
    DiaryEntry.fromJson(data);
    return data;
  }
}
