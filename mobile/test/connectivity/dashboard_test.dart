// The app's own dashboard client and cache against a running backend and its real database.
// Skipped unless given:  --dart-define=CONNECT_URL=… --dart-define=TEST_EMAIL=… --dart-define=TEST_PASSWORD=…
// Use a test admin on a test database, never the real one.
import 'package:construction_management/app/app_providers.dart';
import 'package:construction_management/core/config/app_config.dart';
import 'package:construction_management/core/network/connection.dart';
import 'package:construction_management/data/local/daos/cache_store.dart';
import 'package:construction_management/data/local/database/app_database.dart';
import 'package:construction_management/data/repositories/cached_repository.dart';
import 'package:construction_management/features/dashboard/dashboard_models.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers.dart';

void main() {
  const url = String.fromEnvironment('CONNECT_URL');
  const email = String.fromEnvironment('TEST_EMAIL');
  const password = String.fromEnvironment('TEST_PASSWORD');
  final skip = url.isEmpty || password.isEmpty ? 'no test backend and admin given' : false;

  test('every dashboard reply is read, saved and readable again from the phone', () async {
    final tokens = MemoryTokens();
    final container = ProviderContainer(
      overrides: [
        appConfigProvider.overrideWithValue(
          AppConfig.parse(environment: 'development', apiBaseUrl: url, releaseBuild: false),
        ),
        tokenStorageProvider.overrideWithValue(tokens),
        networkSourceProvider.overrideWithValue(FakeNetwork()),
        serverPingOverride,
      ],
    );
    addTearDown(container.dispose);
    final database = AppDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    final store = CacheStore(database, serverUrl: url);
    tokens.token = (await container.read(authApiProvider).login(email, password)).token;
    final api = container.read(dashboardApiProvider);

    final fetches = <String, Future<Object?> Function()>{
      for (final period in const [
        Period.all,
        Period('today'),
        Period('month'),
        Period('year'),
        Period('custom', '2026-01-01', '2026-01-31'),
      ]) ...{
        'overview.${period.cacheKey}': () => api.overview(period),
        'transactions.${period.cacheKey}': () => api.transactions(period, 1),
      },
      'upcoming': () => api.upcoming(1),
    };
    for (final MapEntry(:key, value: fetch) in fetches.entries) {
      final repository = CachedRepository.summary(store, key, fetch);
      final live = await repository.refresh();
      expect(live.fromServer, isTrue, reason: key);
      expect((await repository.cached())!.data, live.data, reason: key);
    }
    final overview = Overview.fromJson(await store.readSummary('overview.all'));
    expect(overview.money['balance'], matches(r'^-?\d+\.\d{2}$'));
    final rows = DashboardPage.fromJson(await store.readSummary('transactions.all'), Transaction.fromJson);
    expect(rows.total, greaterThanOrEqualTo(rows.items.length));
  }, skip: skip);
}
