import '../../../core/errors/api_exception.dart';
import '../../../core/network/api_client.dart';

/// Where a cached list comes from.
abstract interface class RemoteSource<D> {
  /// The complete list: the saved copy is replaced with it.
  Future<List<D>> fetchAll();
}

/// Reads every page of a list endpoint (`?page=&limit=`, at most 100 a page).
class ApiListSource<D> implements RemoteSource<D> {
  const ApiListSource(this._client, this._path, this._fromJson);

  static const pageSize = 100;
  static const maxPages = 500;

  final ApiClient _client;
  final String _path;
  final D Function(Map<String, dynamic> json) _fromJson;

  @override
  Future<List<D>> fetchAll() async {
    final all = <D>[];
    for (var page = 1; page <= maxPages; page++) {
      final response = await _client.get(
        _path,
        (data) => [for (final item in data! as List) _fromJson((item as Map).cast<String, dynamic>())],
        query: {'page': page, 'limit': pageSize},
      );
      all.addAll(response.data);
      if (response.data.length < pageSize) return all;
    }
    // Saving part of a list would present it as the whole of it.
    throw const ApiException(ApiFailure.badResponse, 'The server sent more records than the app can load.');
  }
}
