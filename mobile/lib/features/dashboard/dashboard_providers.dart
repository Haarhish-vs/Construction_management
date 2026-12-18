import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_providers.dart';
import '../../core/network/connection.dart';
import '../../data/repositories/cached_repository.dart';
import 'dashboard_models.dart';

/// The date filter of the dashboard and its transaction list.
final periodProvider = NotifierProvider<PeriodNotifier, Period>(PeriodNotifier.new);

class PeriodNotifier extends Notifier<Period> {
  @override
  Period build() => Period.all;

  void select(Period period) => state = period;
}

/// The saved copy first, then the server's answer. Runs again when the connection comes back.
Stream<CacheSnapshot<T>> _load<T>(Ref ref, String key, Future<Object?> Function() fetch, T Function(Object?) parse) {
  ref.watch(isOnlineProvider);
  final repository = CachedRepository.summary(ref.watch(cacheStoreProvider), 'dashboard.$key', fetch);
  return repository.load().map(
    (s) => CacheSnapshot(
      data: parse(s.data),
      syncedAt: s.syncedAt,
      fromServer: s.fromServer,
      outdated: s.outdated,
      refreshing: s.refreshing,
      error: s.error,
    ),
  );
}

// Keyed by the period, so one period's figures are never on screen under another's name, even while loading.
final overviewProvider = StreamProvider.autoDispose.family<CacheSnapshot<Overview>, Period>((ref, period) {
  final api = ref.watch(dashboardApiProvider);
  return _load(ref, 'overview.${period.cacheKey}', () => api.overview(period), Overview.fromJson);
});

final transactionsProvider = StreamProvider.autoDispose
    .family<CacheSnapshot<DashboardPage<Transaction>>, (Period, int)>((ref, request) {
      final (period, page) = request;
      final api = ref.watch(dashboardApiProvider);
      return _load(
        ref,
        'transactions.${period.cacheKey}.$page',
        () => api.transactions(period, page),
        (json) => DashboardPage.fromJson(json, Transaction.fromJson),
      );
    });

final upcomingProvider = StreamProvider.autoDispose.family<CacheSnapshot<DashboardPage<Upcoming>>, int>((ref, page) {
  final api = ref.watch(dashboardApiProvider);
  return _load(
    ref,
    'upcoming.$page',
    () => api.upcoming(page),
    (json) => DashboardPage.fromJson(json, Upcoming.fromJson),
  );
});

/// Asks the server again for everything on the dashboard.
void refreshDashboard(WidgetRef ref) {
  ref.invalidate(overviewProvider);
  ref.invalidate(transactionsProvider);
  ref.invalidate(upcomingProvider);
}
