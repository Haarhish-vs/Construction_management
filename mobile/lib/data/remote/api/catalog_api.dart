import '../../../core/network/api_client.dart';
import '../../../features/catalog/catalog_models.dart';

/// The category and material endpoints. Reads are returned as sent, to be saved as they are; each is read once
/// here so that a malformed one is refused instead of saved.
class CatalogApi {
  const CatalogApi(this._client);

  static const pageSize = 20;

  /// Pickers and filters read this many at once.
  static const everything = 100;

  final ApiClient _client;

  Future<Object?> categories(CategoryQuery query, int page, {int limit = pageSize}) async {
    final response = await _client.get(
      '/categories',
      (data) {
        (data! as List).forEach(Category.fromJson);
        return data;
      },
      query: {
        'page': page,
        'limit': limit,
        'status': query.status,
        if (query.search.isNotEmpty) 'search': query.search,
      },
    );
    return {'items': response.data, 'total': response.meta?['total'] ?? 0};
  }

  Future<Object?> category(String id) async => (await _client.get('/categories/$id', _category)).data;

  Future<Object?> createCategory(Map<String, Object?> body) async =>
      (await _client.post('/categories', _category, body: body)).data;

  Future<Object?> updateCategory(String id, Map<String, Object?> body) async =>
      (await _client.patch('/categories/$id', _category, body: body)).data;

  Future<Object?> materials(MaterialQuery query, int page) async {
    final response = await _client.get(
      '/materials',
      (data) {
        (data! as List).forEach(Material.fromJson);
        return data;
      },
      query: {
        'page': page,
        'limit': pageSize,
        'status': query.status,
        'categoryId': ?query.categoryId,
        if (query.search.isNotEmpty) 'search': query.search,
      },
    );
    return {'items': response.data, 'total': response.meta?['total'] ?? 0};
  }

  Future<Object?> material(String id) async => (await _client.get('/materials/$id', _material)).data;

  Future<Object?> createMaterial(Map<String, Object?> body) async =>
      (await _client.post('/materials', _material, body: body)).data;

  Future<Object?> updateMaterial(String id, Map<String, Object?> body) async =>
      (await _client.patch('/materials/$id', _material, body: body)).data;

  /// Units already used, and the usual ones.
  Future<List<String>> units() async =>
      (await _client.get('/materials/units', (data) => [for (final unit in data! as List) unit as String])).data;

  static Object? _category(Object? data) {
    Category.fromJson(data);
    return data;
  }

  static Object? _material(Object? data) {
    Material.fromJson(data);
    return data;
  }
}
