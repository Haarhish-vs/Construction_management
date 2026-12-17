import 'dart:io';

import 'package:construction_management/data/local/daos/datasets.dart';
import 'package:construction_management/data/local/database/app_database.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

/// Stands in for the next app version.
class NextVersion extends AppDatabase {
  NextVersion(super.executor);

  @override
  int get schemaVersion => 2;
}

Future<List<String>> names(AppDatabase db, String type) async =>
    (await db
            .customSelect(
              "select name from sqlite_master where type = '$type' and name not like 'sqlite_%' order by name",
            )
            .get())
        .map((row) => row.read<String>('name'))
        .toList();

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late Directory folder;
  setUp(() => folder = Directory.systemTemp.createTempSync('rd_cache_test'));
  tearDown(() => folder.deleteSync(recursive: true));
  File file() => File('${folder.path}/cache.sqlite');

  test('every server table stores and returns a full record', () async {
    final db = AppDatabase(NativeDatabase.memory());
    final store = memoryStore(db);
    expect(Datasets.all, hasLength(20));
    for (final dataset in Datasets.all) {
      final table = dataset.table(db);
      expect(table.actualTableName, dataset.name);
      final row = dataset.fromJson(sample(table));
      await store.replace<Object?>(dataset, [row], DateTime.now());
      expect(await store.read<Object?>(dataset), [row], reason: dataset.name);
    }
    await db.close();
  });

  test('money arriving as a number is refused', () {
    final db = AppDatabase(NativeDatabase.memory());
    final json = sample(db.payments)..['amount'] = 1250.5;
    expect(() => Datasets.payments.fromJson(json), throwsA(isA<TypeError>()));
  });

  test('saved data survives closing the app', () async {
    final at = DateTime.utc(2026, 12, 18, 9, 30, 0, 123);
    var db = AppDatabase(NativeDatabase(file()));
    await memoryStore(db).replace(Datasets.expenseCategories, [category('a')], at);
    await db.close();
    db = AppDatabase(NativeDatabase(file()));
    final store = memoryStore(db);
    expect(await store.read(Datasets.expenseCategories), [category('a')]);
    expect((await store.state('expense_categories'))!.syncedAt!.isAtSameMomentAs(at), isTrue);
    await db.close();
  });

  test('a failed replace keeps the previous copy and time', () async {
    final db = AppDatabase(NativeDatabase.memory());
    final store = memoryStore(db);
    final first = DateTime.utc(2026, 12, 1);
    await store.replace(Datasets.expenseCategories, [category('a')], first);
    await expectLater(
      store.replace(Datasets.expenseCategories, [category('b'), category('b')], DateTime.utc(2026, 12, 2)),
      throwsA(anything),
    );
    expect(await store.read(Datasets.expenseCategories), [category('a')]);
    expect((await store.lastSyncedAt())!.isAtSameMomentAs(first), isTrue);
    expect((await db.customSelect('pragma integrity_check').getSingle()).read<String>('integrity_check'), 'ok');
    await db.close();
  });

  test('a different server address empties the cache', () async {
    final db = AppDatabase(NativeDatabase.memory());
    final store = memoryStore(db, 'http://one/api/v1');
    await store.replace(Datasets.expenseCategories, [category('a')], DateTime.now());
    await store.saveSummary('dashboard', {'total': '10.00'}, DateTime.now());
    expect(await memoryStore(db, 'http://one/api/v1').read(Datasets.expenseCategories), hasLength(1));
    final other = memoryStore(db, 'http://two/api/v1');
    expect(await other.read(Datasets.expenseCategories), isEmpty);
    expect(await other.readSummary('dashboard'), isNull);
    expect(await other.lastSyncedAt(), isNull);
    await db.close();
  });

  test('clear removes all saved data', () async {
    final store = memoryStore();
    await store.replace(Datasets.expenseCategories, [category('a')], DateTime.now());
    await store.clear();
    expect(await store.read(Datasets.expenseCategories), isEmpty);
    expect(await store.lastSyncedAt(), isNull);
  });

  for (final (label, open) in <(String, AppDatabase Function(QueryExecutor))>[
    ('a newer app version', NextVersion.new),
    ('going back to an older version', AppDatabase.new),
  ]) {
    test('$label rebuilds the cache with its indexes', () async {
      final goingBack = label.startsWith('going');
      var db = goingBack ? NextVersion(NativeDatabase(file())) : AppDatabase(NativeDatabase(file()));
      await memoryStore(db).replace(Datasets.expenseCategories, [category('a')], DateTime.now());
      await db.customStatement('create table left_over (x integer)');
      final indexes = await names(db, 'index');
      await db.close();

      db = open(NativeDatabase(file()));
      expect(await memoryStore(db).read(Datasets.expenseCategories), isEmpty);
      expect(await names(db, 'table'), isNot(contains('left_over')));
      expect(await names(db, 'index'), indexes);
      expect(indexes, contains('idx_expenses_plot_id'));
      expect((await db.customSelect('pragma user_version').getSingle()).read<int>('user_version'), db.schemaVersion);
      await db.close();
    });
  }

  test('no table has a column for a secret', () {
    final db = AppDatabase(NativeDatabase.memory());
    final columns = [for (final t in db.allTables) ...t.$columns.map((c) => '${t.actualTableName}.${c.$name}')];
    expect(columns.where(RegExp('password|token|secret|hash').hasMatch), isEmpty);
    expect(db.allTables.map((t) => t.actualTableName), isNot(contains('admin_users')));
  });
}
