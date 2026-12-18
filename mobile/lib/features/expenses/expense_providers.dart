import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_providers.dart';
import '../../core/errors/api_exception.dart';
import '../../core/network/connection.dart';
import '../../data/local/daos/cache_store.dart';
import '../../data/repositories/cached_repository.dart';
import '../catalog/catalog_providers.dart';
import '../plots/plot_providers.dart';
import 'expense_models.dart';

String _listKey(ExpenseQuery q, int page) =>
    'expenses.list.${q.status}.${q.plotId ?? ''}.${q.categoryId ?? ''}.${q.materialId ?? ''}.${q.from ?? ''}.${q.to ?? ''}.${q.search.toLowerCase()}.$page';

/// One page of the expense list: the saved copy first, then the server's answer.
final expensesProvider = StreamProvider.autoDispose.family<CacheSnapshot<ExpenseList>, (ExpenseQuery, int)>((
  ref,
  request,
) async* {
  final (query, page) = request;
  ref.watch(isOnlineProvider);
  final api = ref.watch(expensesApiProvider);
  final store = ref.watch(cacheStoreProvider);
  final repository = CachedRepository.summary(store, _listKey(query, page), () => api.list(query, page));
  try {
    await for (final s in repository.load()) {
      yield withData(s, ExpenseList.fromJson(s.data));
    }
  } on ApiException catch (error) {
    // Offline, a search or plot filter not asked before is answered from the saved list of all expenses.
    final plain = query.categoryId == null && query.materialId == null && query.from == null && query.to == null;
    final saved = error.status == null && plain && page == 1 ? await _searchSaved(store, query) : null;
    if (saved == null) rethrow;
    yield saved;
  }
});

Future<CacheSnapshot<ExpenseList>?> _searchSaved(CacheStore store, ExpenseQuery query) async {
  final base = (
    search: '',
    status: query.status,
    plotId: null,
    categoryId: null,
    materialId: null,
    from: null,
    to: null,
  );
  final rows = <ExpenseRow>[];
  DateTime? oldest;
  for (var page = 1; ; page++) {
    final state = await store.state(_listKey(base, page));
    final data = await store.readSummary(_listKey(base, page));
    final syncedAt = state?.syncedAt;
    if (data == null || syncedAt == null) break;
    final list = ExpenseList.fromJson(data);
    rows.addAll(list.items);
    if (oldest == null || syncedAt.isBefore(oldest)) oldest = syncedAt;
    if (list.items.isEmpty) break;
  }
  if (oldest == null) return null;
  final term = query.search.toLowerCase();
  final found = rows.where((e) {
    final text = [e.number, e.description, e.plotName ?? '', e.partyName ?? ''].join(' ').toLowerCase();
    final plot = switch (query.plotId) {
      null => true,
      generalPlot => e.plotId == null,
      final id => e.plotId == id,
    };
    return text.contains(term) && plot;
  }).toList();
  var sum = BigInt.zero;
  for (final e in found.where((e) => e.status == 'posted')) {
    sum += paiseOf(e.total);
  }
  return CacheSnapshot(data: ExpenseList(found, found.length, paiseText(sum)), syncedAt: oldest, fromServer: false);
}

final expenseProvider = StreamProvider.autoDispose.family<CacheSnapshot<ExpenseDetail>, String>((ref, id) {
  ref.watch(isOnlineProvider);
  final api = ref.watch(expensesApiProvider);
  final repository = CachedRepository.summary(
    ref.watch(cacheStoreProvider),
    'expenses.detail.$id',
    () => api.expense(id),
  );
  return repository.load().map((s) => withData(s, ExpenseDetail.fromJson(s.data)));
});

final expenseSummaryProvider = StreamProvider.autoDispose.family<CacheSnapshot<ExpenseSummary>, SummaryScope>((
  ref,
  scope,
) {
  ref.watch(isOnlineProvider);
  final api = ref.watch(expensesApiProvider);
  final key = 'expenses.summary.${scope.plotId ?? ''}.${scope.from ?? ''}.${scope.to ?? ''}';
  final repository = CachedRepository.summary(ref.watch(cacheStoreProvider), key, () => api.summary(scope));
  return repository.load().map((s) => withData(s, ExpenseSummary.fromJson(s.data)));
});

/// Accounts and suppliers for the form. Only a convenience offline: a saved copy can be read, nothing can be saved.
final expenseOptionsProvider = StreamProvider.autoDispose<CacheSnapshot<ExpenseOptions>>((ref) {
  ref.watch(isOnlineProvider);
  final api = ref.watch(expensesApiProvider);
  final repository = CachedRepository.summary(ref.watch(cacheStoreProvider), 'expenses.options', api.options);
  return repository.load().map((s) => withData(s, ExpenseOptions.fromJson(s.data)));
});

/// After the server accepted a change. Plot spending, the dashboard and the categories' "used" counts change too.
Future<void> expensesChanged(WidgetRef ref) async {
  await catalogChanged(ref);
  await ref
      .read(cacheStoreProvider)
      .invalidatePrefix('expenses.', DateTime.now().subtract(const Duration(milliseconds: 1)));
  ref.invalidate(expensesProvider);
  ref.invalidate(expenseProvider);
  ref.invalidate(expenseSummaryProvider);
  ref.invalidate(expenseOptionsProvider);
}

/// One key per user action, reused if that same action is sent again after a doubtful answer.
String newRequestKey() {
  final random = Random.secure();
  return List.generate(24, (_) => 'abcdefghijklmnopqrstuvwxyz0123456789'[random.nextInt(36)]).join();
}
