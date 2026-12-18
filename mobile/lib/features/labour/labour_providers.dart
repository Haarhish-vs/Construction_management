import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_providers.dart';
import '../../core/errors/api_exception.dart';
import '../../core/network/connection.dart';
import '../../data/local/daos/cache_store.dart';
import '../../data/repositories/cached_repository.dart';
import '../expenses/expense_providers.dart';
import '../plots/plot_providers.dart' show withData;
import '../../data/remote/api/labour_api.dart';
import 'labour_models.dart';

String _scopeKey(LabourScope s) => '${s.plotId ?? ''}.${s.from ?? ''}.${s.to ?? ''}';

/// The labour figures of one plot (or all), for a date range: the saved copy first, then the server's answer.
final labourSummaryProvider = StreamProvider.autoDispose.family<CacheSnapshot<LabourSummary>, LabourScope>((
  ref,
  scope,
) {
  ref.watch(isOnlineProvider);
  final api = ref.watch(labourApiProvider);
  final repository = CachedRepository.summary(
    ref.watch(cacheStoreProvider),
    'labour.summary.${_scopeKey(scope)}',
    () => api.summary(scope),
  );
  return repository.load().map((s) => withData(s, LabourSummary.fromJson(s.data)));
});

String _workersKey(WorkerQuery q, int page) =>
    'labour.workers.${q.status}.${q.plotId ?? ''}.${q.owed}.${q.search.toLowerCase()}.$page';

/// One page of the worker list.
final workersProvider = StreamProvider.autoDispose.family<CacheSnapshot<WorkerList>, (WorkerQuery, int)>((
  ref,
  request,
) async* {
  final (query, page) = request;
  ref.watch(isOnlineProvider);
  final api = ref.watch(labourApiProvider);
  final store = ref.watch(cacheStoreProvider);
  final repository = CachedRepository.summary(store, _workersKey(query, page), () => api.workers(query, page));
  try {
    await for (final s in repository.load()) {
      yield withData(s, WorkerList.fromJson(s.data));
    }
  } on ApiException catch (error) {
    // Offline, a search not asked before is answered from the saved list of active workers.
    final searchable = error.status == null && query.status == 'active' && !query.owed && page == 1;
    final saved = searchable && query.search.isNotEmpty ? await _searchSaved(store, query) : null;
    if (saved == null) rethrow;
    yield saved;
  }
});

Future<CacheSnapshot<WorkerList>?> _searchSaved(CacheStore store, WorkerQuery query) async {
  final term = query.search.toLowerCase();
  final found = <Worker>[];
  DateTime? oldest;
  for (var page = 1; ; page++) {
    final key = _workersKey((search: '', status: 'active', plotId: query.plotId, owed: false), page);
    final syncedAt = (await store.state(key))?.syncedAt;
    final data = await store.readSummary(key);
    if (data == null || syncedAt == null) break;
    final list = WorkerList.fromJson(data);
    found.addAll(
      list.items.where((w) => [w.name, w.phone ?? '', w.code, w.skill ?? ''].join(' ').toLowerCase().contains(term)),
    );
    if (oldest == null || syncedAt.isBefore(oldest)) oldest = syncedAt;
    if (list.items.isEmpty) break;
  }
  if (oldest == null) return null;
  // The unpaid total is the server's; offline it is only what the found workers add up to, so it is left out.
  return CacheSnapshot(data: WorkerList(found, found.length, '0.00'), syncedAt: oldest, fromServer: false);
}

final workerProvider = StreamProvider.autoDispose.family<CacheSnapshot<Worker>, String>((ref, id) {
  ref.watch(isOnlineProvider);
  final api = ref.watch(labourApiProvider);
  final repository = CachedRepository.summary(ref.watch(cacheStoreProvider), 'labour.worker.$id', () => api.worker(id));
  return repository.load().map((s) => withData(s, Worker.fromJson(s.data)));
});

/// The active workers of a plot, all at once, for marking a day. Never saved: attendance needs the server.
final rosterProvider = FutureProvider.autoDispose.family<List<Worker>, String>((ref, plotId) async {
  final api = ref.watch(labourApiProvider);
  final query = (search: '', status: 'active', plotId: plotId, owed: false);
  return WorkerList.fromJson(await api.workers(query, 1, limit: LabourApi.formLimit)).items;
});

/// Workers who can still be moved to another plot, found by name.
final movableWorkersProvider = FutureProvider.autoDispose.family<List<Worker>, String>((ref, search) async {
  final api = ref.watch(labourApiProvider);
  return WorkerList.fromJson(await api.movableWorkers(search)).items;
});

typedef AttendanceRequest = (String workerId, String state, int page);

final attendanceProvider = StreamProvider.autoDispose.family<CacheSnapshot<AttendanceList>, AttendanceRequest>((
  ref,
  request,
) {
  final (id, state, page) = request;
  ref.watch(isOnlineProvider);
  final api = ref.watch(labourApiProvider);
  final repository = CachedRepository.summary(
    ref.watch(cacheStoreProvider),
    'labour.attendance.$id.$state.$page',
    () => api.attendance(id, state, page),
  );
  return repository.load().map((s) => withData(s, AttendanceList.fromJson(s.data)));
});

/// What a worker is still owed, day by day, for the payment form. Never saved: a payment needs the server.
final workerOwedProvider = FutureProvider.autoDispose.family<WorkerOwed, String>((ref, id) async {
  final api = ref.watch(labourApiProvider);
  return WorkerOwed.fromJson(await api.owed(id));
});

String _daysKey(DayQuery q, int page) =>
    'labour.days.${q.status}.${q.plotId ?? ''}.${q.from ?? ''}.${q.to ?? ''}.$page';

final daysProvider = StreamProvider.autoDispose.family<CacheSnapshot<DayList>, (DayQuery, int)>((ref, request) {
  final (query, page) = request;
  ref.watch(isOnlineProvider);
  final api = ref.watch(labourApiProvider);
  final repository = CachedRepository.summary(
    ref.watch(cacheStoreProvider),
    _daysKey(query, page),
    () => api.days(query, page),
  );
  return repository.load().map((s) => withData(s, DayList.fromJson(s.data)));
});

final dayProvider = StreamProvider.autoDispose.family<CacheSnapshot<LabourDay>, String>((ref, id) {
  ref.watch(isOnlineProvider);
  final api = ref.watch(labourApiProvider);
  final repository = CachedRepository.summary(ref.watch(cacheStoreProvider), 'labour.day.$id', () => api.day(id));
  return repository.load().map((s) => withData(s, LabourDay.fromJson(s.data)));
});

final wagesProvider = StreamProvider.autoDispose.family<CacheSnapshot<WageList>, (WageQuery, int)>((ref, request) {
  final (query, page) = request;
  ref.watch(isOnlineProvider);
  final api = ref.watch(labourApiProvider);
  final repository = CachedRepository.summary(
    ref.watch(cacheStoreProvider),
    'labour.wages.${query.by}.${query.plotId ?? ''}.${query.from ?? ''}.${query.to ?? ''}.$page',
    () => api.wages(query, page),
  );
  return repository.load().map((s) => withData(s, WageList.fromJson(s.data)));
});

final wagePaymentsProvider = StreamProvider.autoDispose.family<CacheSnapshot<WagePaymentList>, (WagePaymentQuery, int)>(
  (ref, request) {
    final (q, page) = request;
    ref.watch(isOnlineProvider);
    final api = ref.watch(labourApiProvider);
    final repository = CachedRepository.summary(
      ref.watch(cacheStoreProvider),
      'labour.payments.${q.status}.${q.workerId ?? ''}.${q.plotId ?? ''}.${q.from ?? ''}.${q.to ?? ''}.$page',
      () => api.payments(q, page),
    );
    return repository.load().map((s) => withData(s, WagePaymentList.fromJson(s.data)));
  },
);

final wagePaymentProvider = StreamProvider.autoDispose.family<CacheSnapshot<WagePaymentDetail>, String>((ref, id) {
  ref.watch(isOnlineProvider);
  final api = ref.watch(labourApiProvider);
  final repository = CachedRepository.summary(
    ref.watch(cacheStoreProvider),
    'labour.payment.$id',
    () => api.payment(id),
  );
  return repository.load().map((s) => withData(s, WagePaymentDetail.fromJson(s.data)));
});

/// After the server accepted a change. Attendance and wages move expenses, account balances, plot spending and the
/// dashboard's labour and unpaid wages, so expenses (and through them the dashboard) are asked again as well.
Future<void> labourChanged(WidgetRef ref) async {
  await expensesChanged(ref);
  await ref
      .read(cacheStoreProvider)
      .invalidatePrefix('labour.', DateTime.now().subtract(const Duration(milliseconds: 1)));
  ref.invalidate(labourSummaryProvider);
  ref.invalidate(workersProvider);
  ref.invalidate(workerProvider);
  ref.invalidate(rosterProvider);
  ref.invalidate(movableWorkersProvider);
  ref.invalidate(attendanceProvider);
  ref.invalidate(workerOwedProvider);
  ref.invalidate(daysProvider);
  ref.invalidate(dayProvider);
  ref.invalidate(wagesProvider);
  ref.invalidate(wagePaymentsProvider);
  ref.invalidate(wagePaymentProvider);
}
