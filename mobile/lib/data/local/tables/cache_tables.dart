// The cache's own bookkeeping.
import 'package:drift/drift.dart';

/// One row per dataset or summary that has been fetched successfully at least once, or marked out of date.
class SyncStates extends Table {
  TextColumn get name => text()();

  /// When the successful fetch was started. Null if there has never been one.
  DateTimeColumn get syncedAt => dateTime().nullable()();

  /// When something made the saved copy out of date.
  DateTimeColumn get invalidatedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {name};
}

/// A figure worked out by the server (balance, outstanding, total), kept exactly as sent.
class CachedSummaries extends Table {
  TextColumn get key => text()();
  TextColumn get json => text()();

  @override
  Set<Column> get primaryKey => {key};
}

class CacheMeta extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column> get primaryKey => {key};
}
