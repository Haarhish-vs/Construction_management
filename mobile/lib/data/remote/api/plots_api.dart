import '../../../core/network/api_client.dart';
import '../../../features/plots/plot_models.dart';

/// The plot and project endpoints. Reads are returned as sent, to be saved as they are; each is read once here
/// so that a malformed one is refused instead of saved.
class PlotsApi {
  const PlotsApi(this._client);

  static const pageSize = 20;

  final ApiClient _client;

  Future<Object?> list(PlotQuery query, int page) async {
    final response = await _client.get(
      '/plots',
      (data) {
        (data! as List).forEach(Plot.fromJson);
        return data;
      },
      query: {
        'page': page,
        'limit': pageSize,
        if (query.search.isNotEmpty) 'search': query.search,
        'status': ?query.status,
        'project': ?query.project,
      },
    );
    return {'items': response.data, 'total': response.meta?['total'] ?? 0, 'active': response.meta?['active'] ?? 0};
  }

  Future<Object?> plot(String id) async => (await _client.get('/plots/$id', _plot)).data;

  Future<List<Owner>> owners(String search) async => (await _client.get(
    '/plots/owners',
    (data) => (data! as List).map(Owner.fromJson).toList(),
    query: {if (search.isNotEmpty) 'search': search},
  )).data;

  Future<Object?> createPlot(Map<String, Object?> body) async => (await _client.post('/plots', _plot, body: body)).data;

  Future<Object?> updatePlot(String id, Map<String, Object?> body) async =>
      (await _client.patch('/plots/$id', _plot, body: body)).data;

  Future<void> createProject(Map<String, Object?> body) => _client.post('/projects', (data) => data, body: body);

  Future<void> updateProject(String id, Map<String, Object?> body) =>
      _client.patch('/projects/$id', (data) => data, body: body);

  Future<void> addStage(String projectId, Map<String, Object?> body) =>
      _client.post('/projects/$projectId/stages', (data) => data, body: body);

  Future<void> updateStage(String projectId, String stageId, Map<String, Object?> body) =>
      _client.patch('/projects/$projectId/stages/$stageId', (data) => data, body: body);

  static Object? _plot(Object? data) {
    PlotDetail.fromJson(data);
    return data;
  }
}
