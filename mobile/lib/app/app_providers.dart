import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/config/app_config.dart';
import '../core/network/api_client.dart';
import '../core/network/connection.dart';
import '../core/storage/token_storage.dart';
import '../data/local/daos/cache_store.dart';
import '../data/local/database/app_database.dart';
import '../data/remote/api/auth_api.dart';
import '../data/remote/api/catalog_api.dart';
import '../data/remote/api/customers_api.dart';
import '../data/remote/api/expenses_api.dart';
import '../data/remote/api/diary_api.dart';
import '../data/remote/api/accounts_api.dart';
import '../data/remote/api/reports_api.dart';
import '../data/remote/api/schedules_api.dart';
import '../data/remote/api/labour_api.dart';
import '../data/remote/api/suppliers_api.dart';
import '../data/remote/api/dashboard_api.dart';
import '../data/remote/api/health_api.dart';
import '../data/remote/api/plots_api.dart';

/// Overridden in `main` with the validated configuration.
final appConfigProvider = Provider<AppConfig>((ref) => throw UnimplementedError('appConfigProvider'));

final tokenStorageProvider = Provider<TokenStorage>((ref) => const SecureTokenStorage());

final dioProvider = Provider<Dio>((ref) {
  final dio = createDio(
    ref.watch(appConfigProvider),
    ref.watch(tokenStorageProvider),
    canWrite: () => ref.read(connectionProvider.notifier).ensureOnline(),
    onUnreachable: () => ref.read(connectionProvider.notifier).check(),
    onRejected: () => ref.read(sessionRejectedProvider.notifier).add(),
  );
  ref.onDispose(dio.close);
  return dio;
});

final apiClientProvider = Provider<ApiClient>((ref) => ApiClient(ref.watch(dioProvider)));

final healthApiProvider = Provider<HealthApi>((ref) => HealthApi(ref.watch(apiClientProvider)));

/// The connection check, on a client of its own so that checking does not set off another check.
Future<void> Function() _ping(Ref ref) {
  final dio = createDio(ref.watch(appConfigProvider), ref.watch(tokenStorageProvider), canWrite: () async => false);
  ref.onDispose(dio.close);
  return HealthApi(ApiClient(dio)).database;
}

/// Passed to `ProviderScope` in `main`.
final serverPingOverride = serverPingProvider.overrideWith(_ping);

final databaseProvider = Provider<AppDatabase>((ref) {
  final database = AppDatabase.onDevice();
  ref.onDispose(database.close);
  return database;
});

final cacheStoreProvider = Provider<CacheStore>(
  (ref) => CacheStore(ref.watch(databaseProvider), serverUrl: ref.watch(appConfigProvider).apiBaseUrl),
);

final authApiProvider = Provider<AuthApi>((ref) => AuthApi(ref.watch(apiClientProvider)));

final dashboardApiProvider = Provider<DashboardApi>((ref) => DashboardApi(ref.watch(apiClientProvider)));

final plotsApiProvider = Provider<PlotsApi>((ref) => PlotsApi(ref.watch(apiClientProvider)));

final customersApiProvider = Provider<CustomersApi>((ref) => CustomersApi(ref.watch(apiClientProvider)));

final suppliersApiProvider = Provider<SuppliersApi>((ref) => SuppliersApi(ref.watch(apiClientProvider)));

final accountsApiProvider = Provider<AccountsApi>((ref) => AccountsApi(ref.watch(apiClientProvider)));

final reportsApiProvider = Provider<ReportsApi>((ref) => ReportsApi(ref.watch(apiClientProvider)));

final schedulesApiProvider = Provider<SchedulesApi>((ref) => SchedulesApi(ref.watch(apiClientProvider)));

final diaryApiProvider = Provider<DiaryApi>((ref) => DiaryApi(ref.watch(apiClientProvider)));

final labourApiProvider = Provider<LabourApi>((ref) => LabourApi(ref.watch(apiClientProvider)));

final expensesApiProvider = Provider<ExpensesApi>((ref) => ExpensesApi(ref.watch(apiClientProvider)));

final catalogApiProvider = Provider<CatalogApi>((ref) => CatalogApi(ref.watch(apiClientProvider)));

/// Counts the times the server has refused the stored token, so the session can end.
final sessionRejectedProvider = NotifierProvider<SessionRejections, int>(SessionRejections.new);

class SessionRejections extends Notifier<int> {
  @override
  int build() => 0;

  void add() => state++;
}
