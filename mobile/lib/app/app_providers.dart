import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/config/app_config.dart';
import '../core/network/api_client.dart';
import '../core/network/connection.dart';
import '../core/storage/token_storage.dart';
import '../data/local/daos/cache_store.dart';
import '../data/local/database/app_database.dart';
import '../data/remote/api/health_api.dart';

/// Overridden in `main` with the validated configuration.
final appConfigProvider = Provider<AppConfig>((ref) => throw UnimplementedError('appConfigProvider'));

final tokenStorageProvider = Provider<TokenStorage>((ref) => const SecureTokenStorage());

final dioProvider = Provider<Dio>((ref) {
  final dio = createDio(
    ref.watch(appConfigProvider),
    ref.watch(tokenStorageProvider),
    canWrite: () => ref.read(connectionProvider.notifier).ensureOnline(),
    onUnreachable: () => ref.read(connectionProvider.notifier).check(),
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

/// When anything was last fetched successfully and saved on this phone.
final lastSyncProvider = FutureProvider.autoDispose<DateTime?>((ref) => ref.watch(cacheStoreProvider).lastSyncedAt());
