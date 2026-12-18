import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_providers.dart';
import '../../core/errors/api_exception.dart';
import '../../core/network/connection.dart';
import '../../data/local/daos/cache_store.dart';
import '../../data/repositories/cached_repository.dart';
import '../plots/plot_providers.dart' show withData;
import 'diary_models.dart';

String _key(DiaryQuery q, int page) =>
    'diary.list.${q.plotId ?? ''}.${q.from ?? ''}.${q.to ?? ''}.${q.search.toLowerCase()}.$page';

/// One page of the diary: the saved copy first, then the server's answer.
final diaryProvider = StreamProvider.autoDispose.family<CacheSnapshot<DiaryList>, (DiaryQuery, int)>((
  ref,
  request,
) async* {
  final (query, page) = request;
  ref.watch(isOnlineProvider);
  final api = ref.watch(diaryApiProvider);
  final store = ref.watch(cacheStoreProvider);
  final repository = CachedRepository.summary(store, _key(query, page), () => api.list(query, page));
  try {
    await for (final s in repository.load()) {
      yield withData(s, DiaryList.fromJson(s.data));
    }
  } on ApiException catch (error) {
    // Offline, a search not asked before is answered from the saved entries of the same plot and dates.
    final saved = error.status == null && query.search.isNotEmpty && page == 1
        ? await _searchSaved(store, query)
        : null;
    if (saved == null) rethrow;
    yield saved;
  }
});

Future<CacheSnapshot<DiaryList>?> _searchSaved(CacheStore store, DiaryQuery query) async {
  final term = query.search.toLowerCase();
  final found = <DiaryEntry>[];
  DateTime? oldest;
  for (var page = 1; ; page++) {
    final key = _key((search: '', plotId: query.plotId, from: query.from, to: query.to), page);
    final syncedAt = (await store.state(key))?.syncedAt;
    final data = await store.readSummary(key);
    if (data == null || syncedAt == null) break;
    final list = DiaryList.fromJson(data);
    found.addAll(
      list.items.where(
        (e) => [e.title, e.workCompleted, e.issues, e.nextDayPlan, e.notes].join(' ').toLowerCase().contains(term),
      ),
    );
    if (oldest == null || syncedAt.isBefore(oldest)) oldest = syncedAt;
    if (list.items.isEmpty) break;
  }
  if (oldest == null) return null;
  return CacheSnapshot(data: DiaryList(found, found.length), syncedAt: oldest, fromServer: false);
}

final diaryEntryProvider = StreamProvider.autoDispose.family<CacheSnapshot<DiaryEntry>, String>((ref, id) {
  ref.watch(isOnlineProvider);
  final api = ref.watch(diaryApiProvider);
  final repository = CachedRepository.summary(ref.watch(cacheStoreProvider), 'diary.entry.$id', () => api.entry(id));
  return repository.load().map((s) => withData(s, DiaryEntry.fromJson(s.data)));
});

/// After the server accepted a change: every saved diary page is asked for again.
Future<void> diaryChanged(WidgetRef ref) async {
  await ref
      .read(cacheStoreProvider)
      .invalidatePrefix('diary.', DateTime.now().subtract(const Duration(milliseconds: 1)));
  ref.invalidate(diaryProvider);
  ref.invalidate(diaryEntryProvider);
}
