import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_providers.dart';
import '../../core/errors/api_exception.dart';
import '../../core/network/connection.dart';
import '../../data/local/daos/cache_store.dart';
import '../../data/repositories/cached_repository.dart';
import '../customers/customer_providers.dart';
import '../dashboard/dashboard_providers.dart';
import 'plot_models.dart';

String _listKey(PlotQuery query, int page) =>
    'plots.list.${query.status ?? ''}.${query.project ?? ''}.${query.search.toLowerCase()}.$page';

/// The same snapshot with its saved JSON read into [data].
CacheSnapshot<T> withData<T>(CacheSnapshot<Object?> s, T data) => CacheSnapshot(
  data: data,
  syncedAt: s.syncedAt,
  fromServer: s.fromServer,
  outdated: s.outdated,
  refreshing: s.refreshing,
  error: s.error,
);

/// One page of the plot list: the saved copy first, then the server's answer.
final plotsProvider = StreamProvider.autoDispose.family<CacheSnapshot<PlotList>, (PlotQuery, int)>((
  ref,
  request,
) async* {
  final (query, page) = request;
  ref.watch(isOnlineProvider);
  final api = ref.watch(plotsApiProvider);
  final store = ref.watch(cacheStoreProvider);
  final repository = CachedRepository.summary(store, _listKey(query, page), () => api.list(query, page));
  try {
    await for (final s in repository.load()) {
      yield withData(s, PlotList.fromJson(s.data));
    }
  } on ApiException catch (error) {
    // Offline, a search or filter not asked before is answered from the saved full list.
    final saved = error.status == null && query != allPlots && page == 1 ? await _searchSaved(store, query) : null;
    if (saved == null) rethrow;
    yield saved;
  }
});

Future<CacheSnapshot<PlotList>?> _searchSaved(CacheStore store, PlotQuery query) async {
  final plots = <Plot>[];
  DateTime? oldest;
  var active = 0;
  for (var page = 1; ; page++) {
    final state = await store.state(_listKey(allPlots, page));
    final data = await store.readSummary(_listKey(allPlots, page));
    final syncedAt = state?.syncedAt;
    if (data == null || syncedAt == null) break;
    final list = PlotList.fromJson(data);
    plots.addAll(list.items);
    active = list.active;
    if (oldest == null || syncedAt.isBefore(oldest)) oldest = syncedAt;
    if (list.items.isEmpty) break;
  }
  if (oldest == null) return null;
  final term = query.search.toLowerCase();
  final found = plots.where((p) {
    final text = [p.name, p.location ?? '', p.owner.name, p.owner.phone].join(' ').toLowerCase();
    final project = switch (query.project) {
      null => true,
      'none' => p.projectStatus == null,
      'any' => p.projectStatus != null,
      final status => p.projectStatus == status,
    };
    return text.contains(term) && (query.status == null || p.status == query.status) && project;
  }).toList();
  return CacheSnapshot(data: PlotList(found, found.length, active), syncedAt: oldest, fromServer: false);
}

final plotProvider = StreamProvider.autoDispose.family<CacheSnapshot<PlotDetail>, String>((ref, id) {
  ref.watch(isOnlineProvider);
  final api = ref.watch(plotsApiProvider);
  final repository = CachedRepository.summary(ref.watch(cacheStoreProvider), 'plots.detail.$id', () => api.plot(id));
  return repository.load().map((s) => withData(s, PlotDetail.fromJson(s.data)));
});

/// After the server accepted a change: what was saved before is out of date, and what is on screen is asked again.
/// [detail] is the server's reply for the plot that changed, saved straight away when there is one.
Future<void> plotsChanged(WidgetRef ref, {Object? detail}) async {
  final store = ref.read(cacheStoreProvider);
  final now = DateTime.now();
  await store.invalidatePrefix('plots.', now.subtract(const Duration(milliseconds: 1)));
  await store.invalidatePrefix('customers.', now.subtract(const Duration(milliseconds: 1)));
  await store.invalidatePrefix('dashboard.', now.subtract(const Duration(milliseconds: 1)));
  if (detail != null) {
    await store.saveSummary('plots.detail.${PlotDetail.fromJson(detail).plot.id}', detail, now);
  }
  ref.invalidate(plotsProvider);
  ref.invalidate(plotProvider);
  ref.invalidate(customersProvider);
  ref.invalidate(customerProvider);
  refreshDashboard(ref);
}
