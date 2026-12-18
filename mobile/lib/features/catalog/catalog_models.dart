// What the category and material endpoints send. Nothing here is worked out or listed in the app.
Map<String, dynamic> _map(Object? json) => (json! as Map).cast<String, dynamic>();

const categoryTypes = {'material': 'Material', 'labour': 'Labour', 'other': 'Other'};
const catalogStatuses = {'all': 'All', 'active': 'Active', 'inactive': 'Inactive'};

typedef CategoryQuery = ({String search, String status});
typedef MaterialQuery = ({String search, String status, String? categoryId});

const allCategories = (search: '', status: 'all');
const allMaterials = (search: '', status: 'all', categoryId: null);

class Category {
  Category.fromJson(Object? json) : this._(_map(json));

  Category._(Map<String, dynamic> map)
    : id = map['id'] as String,
      name = map['name'] as String,
      type = map['type'] as String,
      isActive = map['isActive'] as bool,
      materialCount = map['materialCount'] as int,
      usedCount = map['usedCount'] as int;

  final String id, name, type;
  final bool isActive;

  /// Materials under it, and bill lines that use it. A category in use cannot change type.
  final int materialCount, usedCount;
}

class CategoryList {
  const CategoryList(this.items, this.total);

  factory CategoryList.fromJson(Object? json) {
    final map = _map(json);
    return CategoryList((map['items'] as List).map(Category.fromJson).toList(), map['total'] as int);
  }

  final List<Category> items;
  final int total;
}

class Material {
  Material.fromJson(Object? json) : this._(_map(json));

  Material._(Map<String, dynamic> map)
    : id = map['id'] as String,
      name = map['name'] as String,
      categoryId = map['categoryId'] as String,
      categoryName = map['categoryName'] as String,
      categoryActive = map['categoryActive'] as bool,
      unit = map['unit'] as String?,
      isActive = map['isActive'] as bool,
      usedCount = map['usedCount'] as int;

  final String id, name, categoryId, categoryName;
  final String? unit;
  final bool categoryActive, isActive;
  final int usedCount;
}

class MaterialList {
  const MaterialList(this.items, this.total);

  factory MaterialList.fromJson(Object? json) {
    final map = _map(json);
    return MaterialList((map['items'] as List).map(Material.fromJson).toList(), map['total'] as int);
  }

  final List<Material> items;
  final int total;
}
