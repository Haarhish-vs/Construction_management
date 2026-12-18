import 'package:construction_management/core/errors/api_exception.dart';
import 'package:construction_management/data/remote/api/catalog_api.dart';
import 'package:construction_management/features/catalog/catalog_models.dart';

Map<String, Object?> categoryJson(String id, String name, {String type = 'material', bool isActive = true}) => {
  'id': id,
  'name': name,
  'type': type,
  'isActive': isActive,
  'isSystem': true,
  'displayOrder': 1,
  'materialCount': id == 'c1' ? 1 : 0,
  'usedCount': id == 'c1' ? 3 : 0,
};

Map<String, Object?> materialJson(String id, String name, String categoryId, String categoryName, {String? unit}) => {
  'id': id,
  'name': name,
  'categoryId': categoryId,
  'categoryName': categoryName,
  'categoryActive': true,
  'unit': unit,
  'isActive': true,
  'usedCount': 0,
};

class FakeCatalogApi implements CatalogApi {
  var categories_ = <Map<String, Object?>>[
    categoryJson('c1', 'Cement'),
    categoryJson('c2', 'Labour', type: 'labour'),
    categoryJson('c3', 'Wood', isActive: false),
  ];
  var materials_ = <Map<String, Object?>>[
    materialJson('m1', 'OPC cement', 'c1', 'Cement', unit: 'bags'),
    materialJson('m2', 'Teak', 'c3', 'Wood', unit: 'kg'),
  ];
  ApiException? failure;
  ApiException? refusal;
  final calls = <String>[];
  Map<String, Object?>? sent;

  Future<T> _answer<T>(String call, T value) async {
    calls.add(call);
    if (failure case final error?) throw error;
    return value;
  }

  Future<Object?> _write(String call, Object? value) async {
    calls.add(call);
    if (refusal case final error?) throw error;
    return value;
  }

  static bool _match(String name, String search) => name.toLowerCase().contains(search.toLowerCase());
  static bool _status(Object? active, String status) => status == 'all' || active == (status == 'active');

  @override
  Future<Object?> categories(CategoryQuery query, int page, {int limit = CatalogApi.pageSize}) {
    final found = categories_
        .where((c) => _match(c['name']! as String, query.search) && _status(c['isActive'], query.status))
        .toList();
    final first = (page - 1) * limit;
    return _answer('categories ${query.status} ${query.search} $page', {
      'items': found.skip(first).take(limit).toList(),
      'total': found.length,
    });
  }

  @override
  Future<Object?> category(String id) => _answer('category $id', categories_.firstWhere((c) => c['id'] == id));

  @override
  Future<Object?> createCategory(Map<String, Object?> body) {
    sent = body;
    return _write('createCategory', categoryJson('c9', body['name']! as String));
  }

  @override
  Future<Object?> updateCategory(String id, Map<String, Object?> body) {
    sent = body;
    return _write('updateCategory $id', categories_.firstWhere((c) => c['id'] == id));
  }

  @override
  Future<Object?> materials(MaterialQuery query, int page) {
    final found = materials_
        .where((m) => _match(m['name']! as String, query.search) && _status(m['isActive'], query.status))
        .where((m) => query.categoryId == null || m['categoryId'] == query.categoryId)
        .toList();
    final first = (page - 1) * CatalogApi.pageSize;
    return _answer('materials ${query.status} ${query.categoryId} ${query.search} $page', {
      'items': found.skip(first).take(CatalogApi.pageSize).toList(),
      'total': found.length,
    });
  }

  @override
  Future<Object?> material(String id) => _answer('material $id', materials_.firstWhere((m) => m['id'] == id));

  @override
  Future<Object?> createMaterial(Map<String, Object?> body) {
    sent = body;
    return _write('createMaterial', materialJson('m9', body['name']! as String, 'c1', 'Cement'));
  }

  @override
  Future<Object?> updateMaterial(String id, Map<String, Object?> body) {
    sent = body;
    return _write('updateMaterial $id', materials_.firstWhere((m) => m['id'] == id));
  }

  @override
  Future<List<String>> units() => _answer('units', ['bags', 'kg', 'nos']);
}
