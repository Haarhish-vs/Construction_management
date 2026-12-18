import 'dart:convert';

import 'package:drift/drift.dart';

import '../database/app_database.dart';
import 'datasets.dart';

/// All reading and writing of the cache goes through here.
class CacheStore {
  CacheStore(this._db, {required this.serverUrl});

  final AppDatabase _db;
  final String serverUrl;

  /// Data fetched from one server must never be shown as another server's, so a change of address empties the cache.
  late final Future<void> _ready = _db.transaction(() async {
    final saved = await (_db.select(_db.cacheMeta)..where((m) => m.key.equals('serverUrl'))).getSingleOrNull();
    if (saved?.value == serverUrl) return;
    await _empty();
    await _db.into(_db.cacheMeta).insertOnConflictUpdate(CacheMetaCompanion.insert(key: 'serverUrl', value: serverUrl));
  });

  Future<List<D>> read<D>(Dataset<D> dataset) async {
    await _ready;
    return _db.select(dataset.table(_db)).get();
  }

  /// Swaps the saved copy for [rows], which must be the complete list, so records removed on the server go too.
  /// All or nothing: if one row cannot be stored, the previous copy stays.
  Future<void> replace<D>(Dataset<D> dataset, List<D> rows, DateTime fetchedAt) async {
    await _ready;
    await _db.transaction(() async {
      final table = dataset.table(_db);
      await _db.delete(table).go();
      for (final row in rows) {
        await _db.into(table).insert(row as Insertable<D>);
      }
      await _markSynced(dataset.name, fetchedAt);
    });
  }

  Future<Object?> readSummary(String key) async {
    await _ready;
    final row = await (_db.select(_db.cachedSummaries)..where((s) => s.key.equals(key))).getSingleOrNull();
    return row == null ? null : jsonDecode(row.json);
  }

  Future<void> saveSummary(String key, Object? data, DateTime fetchedAt) async {
    await _ready;
    await _db.transaction(() async {
      await _db
          .into(_db.cachedSummaries)
          .insertOnConflictUpdate(CachedSummariesCompanion.insert(key: key, json: jsonEncode(data)));
      await _markSynced(key, fetchedAt);
    });
  }

  Future<SyncState?> state(String name) async {
    await _ready;
    return (_db.select(_db.syncStates)..where((s) => s.name.equals(name))).getSingleOrNull();
  }

  /// The most recent successful fetch of anything, or null if nothing has been saved.
  Future<DateTime?> lastSyncedAt() async {
    await _ready;
    final times = (await _db.select(_db.syncStates).get()).map((s) => s.syncedAt).nonNulls.toList()..sort();
    return times.lastOrNull;
  }

  /// Marks copies as out of date, for example after a write that changes them.
  Future<void> invalidate(Iterable<String> names, DateTime at) async {
    await _ready;
    await _db.transaction(() async {
      for (final name in names) {
        await _db
            .into(_db.syncStates)
            .insert(
              SyncStatesCompanion.insert(name: name, invalidatedAt: Value(at)),
              onConflict: DoUpdate((_) => SyncStatesCompanion(invalidatedAt: Value(at))),
            );
      }
    });
  }

  /// Marks every saved copy whose name starts with [prefix] as out of date.
  Future<void> invalidatePrefix(String prefix, DateTime at) async {
    await _ready;
    await (_db.update(
      _db.syncStates,
    )..where((s) => s.name.like('$prefix%'))).write(SyncStatesCompanion(invalidatedAt: Value(at)));
  }

  /// Removes all saved data (sign-out).
  Future<void> clear() async {
    await _ready;
    await _db.transaction(_empty);
  }

  // `invalidatedAt` is left alone: a change made while this fetch was running still counts.
  Future<void> _markSynced(String name, DateTime at) => _db
      .into(_db.syncStates)
      .insert(
        SyncStatesCompanion.insert(name: name, syncedAt: Value(at)),
        onConflict: DoUpdate((_) => SyncStatesCompanion(syncedAt: Value(at))),
      );

  Future<void> _empty() async {
    for (final table in _db.allTables) {
      if (table.actualTableName != _db.cacheMeta.actualTableName) await _db.delete(table).go();
    }
  }
}
