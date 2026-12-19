import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_providers.dart';
import '../../core/network/connection.dart';
import '../../data/repositories/cached_repository.dart';
import '../plots/plot_providers.dart' show withData;
import 'report_models.dart';

/// The report cache: kept apart by name, so one period's figures are never shown for another.
String _key(String kind, List<String?> parts) => 'reports.$kind.${parts.map((p) => p ?? '').join('.')}';

typedef SeriesRequest = ({String by, String? plotId, String? from, String? to});

final expenseSeriesProvider = StreamProvider.autoDispose.family<CacheSnapshot<ExpenseSeries>, SeriesRequest>((ref, r) {
  ref.watch(isOnlineProvider);
  final api = ref.watch(reportsApiProvider);
  final repository = CachedRepository.summary(
    ref.watch(cacheStoreProvider),
    _key('series', [r.by, r.plotId, r.from, r.to]),
    () => api.series(r.by, r.plotId, r.from, r.to),
  );
  return repository.load().map((s) => withData(s, ExpenseSeries.fromJson(s.data)));
});

typedef RangeRequest = ({String? from, String? to});

final reconciliationProvider = StreamProvider.autoDispose.family<CacheSnapshot<Reconciliation>, RangeRequest>((ref, r) {
  ref.watch(isOnlineProvider);
  final api = ref.watch(reportsApiProvider);
  final repository = CachedRepository.summary(
    ref.watch(cacheStoreProvider),
    _key('reconciliation', [r.from, r.to]),
    () => api.reconciliation(r.from, r.to),
  );
  return repository.load().map((s) => withData(s, Reconciliation.fromJson(s.data)));
});

final accountsReportProvider = StreamProvider.autoDispose.family<CacheSnapshot<AccountsReport>, RangeRequest>((ref, r) {
  ref.watch(isOnlineProvider);
  final api = ref.watch(reportsApiProvider);
  final repository = CachedRepository.summary(
    ref.watch(cacheStoreProvider),
    _key('accounts', [r.from, r.to]),
    () => api.accounts(r.from, r.to),
  );
  return repository.load().map((s) => withData(s, AccountsReport.fromJson(s.data)));
});

typedef StatementRequest = ({String id, String? from, String? to, int page});

final statementProvider = StreamProvider.autoDispose.family<CacheSnapshot<Statement>, StatementRequest>((ref, r) {
  ref.watch(isOnlineProvider);
  final api = ref.watch(reportsApiProvider);
  final repository = CachedRepository.summary(
    ref.watch(cacheStoreProvider),
    _key('statement', [r.id, r.from, r.to, '${r.page}']),
    () => api.statement(r.id, r.from, r.to, r.page),
  );
  return repository.load().map((s) => withData(s, Statement.fromJson(s.data, (s.data! as Map)['total'] as int)));
});
