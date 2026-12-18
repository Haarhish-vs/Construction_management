import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_providers.dart';
import '../../core/errors/api_exception.dart';
import '../../core/network/connection.dart';
import '../../data/local/daos/cache_store.dart';
import '../../data/repositories/cached_repository.dart';
import '../expenses/expense_providers.dart';
import '../plots/plot_providers.dart' show withData;
import 'supplier_models.dart';

String _listKey(SupplierQuery q, int page) => 'suppliers.list.${q.status}.${q.owing}.${q.search.toLowerCase()}.$page';

/// One page of the supplier list: the saved copy first, then the server's answer.
final suppliersProvider = StreamProvider.autoDispose.family<CacheSnapshot<SupplierList>, (SupplierQuery, int)>((
  ref,
  request,
) async* {
  final (query, page) = request;
  ref.watch(isOnlineProvider);
  final api = ref.watch(suppliersApiProvider);
  final store = ref.watch(cacheStoreProvider);
  final repository = CachedRepository.summary(store, _listKey(query, page), () => api.list(query, page));
  try {
    await for (final s in repository.load()) {
      yield withData(s, SupplierList.fromJson(s.data));
    }
  } on ApiException catch (error) {
    // Offline, a search not asked before is answered from the saved list of active suppliers.
    final searchable = error.status == null && query.status == 'active' && !query.owing && page == 1;
    final saved = searchable && query.search.isNotEmpty ? await _searchSaved(store, query.search.toLowerCase()) : null;
    if (saved == null) rethrow;
    yield saved;
  }
});

Future<CacheSnapshot<SupplierList>?> _searchSaved(CacheStore store, String term) async {
  final found = <Supplier>[];
  DateTime? oldest;
  String due = '0.00';
  for (var page = 1; ; page++) {
    final key = _listKey(allSuppliers, page);
    final syncedAt = (await store.state(key))?.syncedAt;
    final data = await store.readSummary(key);
    if (data == null || syncedAt == null) break;
    final list = SupplierList.fromJson(data);
    due = list.due;
    found.addAll(
      list.items.where((s) => [s.name, s.phone ?? '', s.email ?? '', s.code].join(' ').toLowerCase().contains(term)),
    );
    if (oldest == null || syncedAt.isBefore(oldest)) oldest = syncedAt;
    if (list.items.isEmpty) break;
  }
  if (oldest == null) return null;
  final owing = found.where((s) => s.isOwed).length;
  return CacheSnapshot(data: SupplierList(found, found.length, due, owing), syncedAt: oldest, fromServer: false);
}

final supplierProvider = StreamProvider.autoDispose.family<CacheSnapshot<Supplier>, String>((ref, id) {
  ref.watch(isOnlineProvider);
  final api = ref.watch(suppliersApiProvider);
  final repository = CachedRepository.summary(
    ref.watch(cacheStoreProvider),
    'suppliers.detail.$id',
    () => api.supplier(id),
  );
  return repository.load().map((s) => withData(s, Supplier.fromJson(s.data)));
});

typedef BillsRequest = (String supplierId, String state, int page);

final supplierBillsProvider = StreamProvider.autoDispose.family<CacheSnapshot<BillList>, BillsRequest>((ref, request) {
  final (id, state, page) = request;
  ref.watch(isOnlineProvider);
  final api = ref.watch(suppliersApiProvider);
  final repository = CachedRepository.summary(
    ref.watch(cacheStoreProvider),
    'suppliers.bills.$id.$state.$page',
    () => api.bills(id, state, page),
  );
  return repository.load().map((s) => withData(s, BillList.fromJson(s.data)));
});

/// Every unpaid bill of a supplier, oldest first, for the payment form. Never saved: a payment needs the server.
final openBillsProvider = FutureProvider.autoDispose.family<BillList, String>((ref, id) async {
  final api = ref.watch(suppliersApiProvider);
  return BillList.fromJson(await api.bills(id, 'open', 1, limit: 100));
});

final supplierPaymentsProvider = StreamProvider.autoDispose.family<CacheSnapshot<PaymentList>, (String, int)>((
  ref,
  request,
) {
  final (id, page) = request;
  ref.watch(isOnlineProvider);
  final api = ref.watch(suppliersApiProvider);
  final repository = CachedRepository.summary(
    ref.watch(cacheStoreProvider),
    'suppliers.payments.$id.$page',
    () => api.supplierPayments(id, page),
  );
  return repository.load().map((s) => withData(s, PaymentList.fromJson(s.data)));
});

String _paymentsKey(PaymentQuery q, int page) =>
    'payments.list.${q.status}.${q.supplierId ?? ''}.${q.from ?? ''}.${q.to ?? ''}.${q.search.toLowerCase()}.$page';

final paymentsProvider = StreamProvider.autoDispose.family<CacheSnapshot<PaymentList>, (PaymentQuery, int)>((
  ref,
  request,
) {
  final (query, page) = request;
  ref.watch(isOnlineProvider);
  final api = ref.watch(suppliersApiProvider);
  final repository = CachedRepository.summary(
    ref.watch(cacheStoreProvider),
    _paymentsKey(query, page),
    () => api.payments(query, page),
  );
  return repository.load().map((s) => withData(s, PaymentList.fromJson(s.data)));
});

final paymentProvider = StreamProvider.autoDispose.family<CacheSnapshot<PaymentDetail>, String>((ref, id) {
  ref.watch(isOnlineProvider);
  final api = ref.watch(suppliersApiProvider);
  final repository = CachedRepository.summary(
    ref.watch(cacheStoreProvider),
    'payments.detail.$id',
    () => api.payment(id),
  );
  return repository.load().map((s) => withData(s, PaymentDetail.fromJson(s.data)));
});

/// After the server accepted a change. A payment moves account balances, expense bills' paid amounts and the
/// dashboard's supplier due, so expenses (and through them the dashboard) are asked again as well.
Future<void> suppliersChanged(WidgetRef ref) async {
  await expensesChanged(ref);
  final store = ref.read(cacheStoreProvider);
  final before = DateTime.now().subtract(const Duration(milliseconds: 1));
  await store.invalidatePrefix('suppliers.', before);
  await store.invalidatePrefix('payments.', before);
  ref.invalidate(suppliersProvider);
  ref.invalidate(supplierProvider);
  ref.invalidate(supplierBillsProvider);
  ref.invalidate(openBillsProvider);
  ref.invalidate(supplierPaymentsProvider);
  ref.invalidate(paymentsProvider);
  ref.invalidate(paymentProvider);
}
