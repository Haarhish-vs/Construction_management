import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../tables/cache_tables.dart';
import '../tables/server_tables.dart';

part 'app_database.g.dart';

/// The on-phone copy of server data. Everything in it can be fetched again, so it is never the only copy.
@DriftDatabase(
  tables: [
    Customers,
    Plots,
    ConstructionProjects,
    ConstructionSchedules,
    DailyNotes,
    Parties,
    PartyRoleAssignments,
    LabourWorkers,
    LabourEntries,
    LabourEntryWorkers,
    ExpenseCategories,
    Materials,
    Expenses,
    ExpenseItems,
    FinancialAccounts,
    AccountTransactions,
    AccountLedgerEntries,
    Payments,
    PaymentAllocations,
    ScheduledPayments,
    SyncStates,
    CachedSummaries,
    CacheMeta,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.executor);

  /// The database in the app's private storage.
  AppDatabase.onDevice()
    : super(
        LazyDatabase(() async {
          final folder = await getApplicationSupportDirectory();
          return NativeDatabase.createInBackground(File(p.join(folder.path, 'rd_cache.sqlite')));
        }),
      );

  /// Raise this on any table change.
  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) => m.createAll(),
    // A different version, newer or older: throw the copy away and fetch again. Safe only because nothing
    // is ever written here that the server does not already have.
    onUpgrade: (m, from, to) async {
      final old = await customSelect(
        "select type, name from sqlite_master where type in ('table', 'index') and name not like 'sqlite_%'",
      ).get();
      // Tables first: dropping a table also drops its indexes.
      for (final type in ['table', 'index']) {
        for (final row in old.where((row) => row.read<String>('type') == type)) {
          await customStatement('drop $type if exists "${row.read<String>('name')}"');
        }
      }
      await m.createAll();
    },
  );
}
