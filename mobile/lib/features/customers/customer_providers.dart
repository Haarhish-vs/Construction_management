import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_providers.dart';
import '../../core/errors/api_exception.dart';
import '../../core/network/connection.dart';
import '../../data/local/daos/cache_store.dart';
import '../../data/repositories/cached_repository.dart';
import '../plots/plot_providers.dart';
import 'customer_models.dart';

String _listKey(CustomerQuery query, int page) => 'customers.list.${query.status}.${query.search.toLowerCase()}.$page';

/// One page of the customer list: the saved copy first, then the server's answer.
final customersProvider = StreamProvider.autoDispose.family<CacheSnapshot<CustomerList>, (CustomerQuery, int)>((
  ref,
  request,
) async* {
  final (query, page) = request;
  ref.watch(isOnlineProvider);
  final api = ref.watch(customersApiProvider);
  final store = ref.watch(cacheStoreProvider);
  final repository = CachedRepository.summary(store, _listKey(query, page), () => api.list(query, page));
  try {
    await for (final s in repository.load()) {
      yield withData(s, CustomerList.fromJson(s.data));
    }
  } on ApiException catch (error) {
    // Offline, a search not asked before is answered from the saved list of active customers.
    final searchable = error.status == null && query.status == 'active' && query.search.isNotEmpty && page == 1;
    final saved = searchable ? await _searchSaved(store, query.search.toLowerCase()) : null;
    if (saved == null) rethrow;
    yield saved;
  }
});

Future<CacheSnapshot<CustomerList>?> _searchSaved(CacheStore store, String term) async {
  final found = <Customer>[];
  DateTime? oldest;
  for (var page = 1; ; page++) {
    final syncedAt = (await store.state(_listKey(allCustomers, page)))?.syncedAt;
    final data = await store.readSummary(_listKey(allCustomers, page));
    if (data == null || syncedAt == null) break;
    final list = CustomerList.fromJson(data);
    found.addAll(
      list.items.where(
        (c) => [c.name, c.phone, c.alternatePhone ?? '', c.email ?? ''].join(' ').toLowerCase().contains(term),
      ),
    );
    if (oldest == null || syncedAt.isBefore(oldest)) oldest = syncedAt;
    if (list.items.isEmpty) break;
  }
  if (oldest == null) return null;
  return CacheSnapshot(data: CustomerList(found, found.length), syncedAt: oldest, fromServer: false);
}

final customerProvider = StreamProvider.autoDispose.family<CacheSnapshot<CustomerDetail>, String>((ref, id) {
  ref.watch(isOnlineProvider);
  final api = ref.watch(customersApiProvider);
  final repository = CachedRepository.summary(
    ref.watch(cacheStoreProvider),
    'customers.detail.$id',
    () => api.customer(id),
  );
  return repository.load().map((s) => withData(s, CustomerDetail.fromJson(s.data)));
});

/// After the server accepted a change. Owners show on plot screens too, so those are asked again as well.
/// [detail] is the server's reply for the customer that changed.
Future<void> customersChanged(WidgetRef ref, {Object? detail}) async {
  final store = ref.read(cacheStoreProvider);
  await plotsChanged(ref);
  if (detail != null) {
    await store.saveSummary('customers.detail.${CustomerDetail.fromJson(detail).id}', detail, DateTime.now());
  }
}
