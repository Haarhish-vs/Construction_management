import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_providers.dart';
import '../../core/errors/api_exception.dart';
import '../../core/network/connection.dart';
import '../../core/notifications/reminder_notifier.dart';
import '../../core/utils/money.dart';
import '../../data/local/daos/cache_store.dart';
import '../../data/repositories/cached_repository.dart';
import '../plots/plot_providers.dart' show withData;
import 'schedule_models.dart';

String _key(ScheduleQuery q, int page) =>
    'schedules.list.${q.view}.${q.kind ?? ''}.${q.plotId ?? ''}.${q.priority ?? ''}.${q.search.toLowerCase()}.$page';

/// One page of the schedule list: the saved copy first, then the server's answer.
final schedulesProvider = StreamProvider.autoDispose.family<CacheSnapshot<ScheduleList>, (ScheduleQuery, int)>((
  ref,
  request,
) async* {
  final (query, page) = request;
  ref.watch(isOnlineProvider);
  final api = ref.watch(schedulesApiProvider);
  final store = ref.watch(cacheStoreProvider);
  final repository = CachedRepository.summary(store, _key(query, page), () => api.list(query, page));
  try {
    await for (final s in repository.load()) {
      yield withData(s, ScheduleList.fromJson(s.data));
    }
  } on ApiException catch (error) {
    // Offline, a search not asked before is answered from the saved first pages of the same tab.
    final saved = error.status == null && query.search.isNotEmpty && page == 1
        ? await _searchSaved(store, query)
        : null;
    if (saved == null) rethrow;
    yield saved;
  }
});

Future<CacheSnapshot<ScheduleList>?> _searchSaved(CacheStore store, ScheduleQuery query) async {
  final term = query.search.toLowerCase();
  final found = <ScheduleItem>[];
  DateTime? oldest;
  for (var page = 1; ; page++) {
    final key = _key((
      view: query.view,
      kind: query.kind,
      plotId: query.plotId,
      priority: query.priority,
      search: '',
    ), page);
    final syncedAt = (await store.state(key))?.syncedAt;
    final data = await store.readSummary(key);
    if (data == null || syncedAt == null) break;
    final list = ScheduleList.fromJson(data);
    found.addAll(
      list.items.where(
        (e) => [
          e.title,
          e.description,
          e.plotName,
          e.supplierName,
        ].whereType<String>().join(' ').toLowerCase().contains(term),
      ),
    );
    if (oldest == null || syncedAt.isBefore(oldest)) oldest = syncedAt;
    if (list.items.isEmpty) break;
  }
  if (oldest == null) return null;
  return CacheSnapshot(data: ScheduleList(found, found.length), syncedAt: oldest, fromServer: false);
}

final scheduleSummaryProvider = StreamProvider.autoDispose<CacheSnapshot<ScheduleSummary>>((ref) {
  ref.watch(isOnlineProvider);
  final api = ref.watch(schedulesApiProvider);
  final repository = CachedRepository.summary(ref.watch(cacheStoreProvider), 'schedules.summary', api.summary);
  return repository.load().map((s) => withData(s, ScheduleSummary.fromJson(s.data)));
});

final scheduleProvider = StreamProvider.autoDispose.family<CacheSnapshot<ScheduleItem>, String>((ref, id) {
  ref.watch(isOnlineProvider);
  final api = ref.watch(schedulesApiProvider);
  final repository = CachedRepository.summary(ref.watch(cacheStoreProvider), 'schedules.item.$id', () => api.item(id));
  return repository.load().map((s) => withData(s, ScheduleItem.fromJson(s.data)));
});

/// The dates with something on them from [from] to [to], for the calendar and for the phone's reminders.
final occurrencesProvider = StreamProvider.autoDispose.family<CacheSnapshot<List<ScheduleItem>>, (String, String)>((
  ref,
  range,
) {
  ref.watch(isOnlineProvider);
  final api = ref.watch(schedulesApiProvider);
  final (from, to) = range;
  final repository = CachedRepository.summary(
    ref.watch(cacheStoreProvider),
    'schedules.occurrences.$from.$to',
    () => api.occurrences(from, to),
  );
  return repository.load().map((s) => withData(s, [for (final e in s.data! as List) ScheduleItem.fromJson(e)]));
});

/// After the server accepted a change: every saved schedule page is asked for again, and the reminders re-synced.
Future<void> schedulesChanged(WidgetRef ref) async {
  await ref
      .read(cacheStoreProvider)
      .invalidatePrefix('schedules.', DateTime.now().subtract(const Duration(milliseconds: 1)));
  ref.invalidate(schedulesProvider);
  ref.invalidate(scheduleSummaryProvider);
  ref.invalidate(scheduleProvider);
  ref.invalidate(occurrencesProvider);
}

/// What rings for one schedule on one date: its title, and a line saying what and where.
ReminderInput reminderFor(ScheduleItem item) {
  final where = item.isSupplier ? 'Supplier payment due' : item.kindLabel;
  final detail = [
    where,
    ?item.plotName,
    if (item.isSupplier && item.amount != null) formatMoney(item.amount!),
    if (item.dueTime != null) timeLabel(item.dueTime),
  ].join(' · ');
  return ReminderInput(
    scheduleId: item.id,
    date: item.dueDate,
    time: item.dueTime,
    leadMinutes: item.remindBeforeMinutes,
    title: item.title,
    body: detail,
  );
}
