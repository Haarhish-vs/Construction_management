import 'package:construction_management/core/errors/api_exception.dart';
import 'package:construction_management/data/local/daos/cache_store.dart';
import 'package:construction_management/data/local/database/app_database.dart';
import 'package:construction_management/data/remote/api/list_source.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';

const offline = ApiException(ApiFailure.network, 'Cannot reach the server.');

/// A row as the API would send it, with every column filled.
Map<String, dynamic> sample(TableInfo<Table, Object?> table, {String id = 'id-1'}) => {
  for (final column in table.$columns)
    column.$name.replaceAllMapped(RegExp('_(.)'), (m) => m[1]!.toUpperCase()): switch (column.type) {
      DriftSqlType.bool => true,
      DriftSqlType.int => 7,
      _ => column.$name == 'id' ? id : '1250.50',
    },
};

ExpenseCategory category(String id, [String name = 'Cement']) => ExpenseCategory(
  id: id,
  name: name,
  categoryType: 'material',
  displayOrder: 1,
  isSystem: false,
  isActive: true,
  createdAt: '2026-12-01T10:00:00Z',
  updatedAt: '2026-12-01T10:00:00Z',
);

class FakeSource<D> implements RemoteSource<D> {
  FakeSource(this.rows);

  List<D> rows;
  ApiException? failure;
  int calls = 0;

  @override
  Future<List<D>> fetchAll() async {
    calls++;
    final error = failure;
    if (error != null) throw error;
    return rows;
  }
}

CacheStore memoryStore([AppDatabase? database, String url = 'http://server/api/v1']) =>
    CacheStore(database ?? AppDatabase(NativeDatabase.memory()), serverUrl: url);
