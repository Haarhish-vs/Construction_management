import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_providers.dart';
import '../../core/errors/api_exception.dart';
import '../../core/network/connection.dart';
import '../../data/local/daos/cache_store.dart';
import '../../data/repositories/cached_repository.dart';
import '../plots/plot_providers.dart';
import 'catalog_models.dart';

String _categoriesKey(CategoryQuery q, int page) => 'catalog.categories.${q.status}.${q.search.toLowerCase()}.$page';
String _materialsKey(MaterialQuery q, int page) =>
    'catalog.materials.${q.status}.${q.categoryId ?? ''}.${q.search.toLowerCase()}.$page';

/// Everything saved for a list, page after page, with the time of the oldest page. Null when nothing is saved.
Future<(List<T>, DateTime)?> _savedPages<T>(
  CacheStore store,
  String Function(int page) key,
  List<T> Function(Object? json) read,
) async {
  final all = <T>[];
  DateTime? oldest;
  for (var page = 1; ; page++) {
    final syncedAt = (await store.state(key(page)))?.syncedAt;
    final data = await store.readSummary(key(page));
    if (data == null || syncedAt == null) break;
    final items = read(data);
    all.addAll(items);
    if (oldest == null || syncedAt.isBefore(oldest)) oldest = syncedAt;
    if (items.isEmpty) break;
  }
  return oldest == null ? null : (all, oldest);
}

/// One page of the category list: the saved copy first, then the server's answer.
final categoriesProvider = StreamProvider.autoDispose.family<CacheSnapshot<CategoryList>, (CategoryQuery, int)>((
  ref,
  request,
) async* {
  final (query, page) = request;
  ref.watch(isOnlineProvider);
  final api = ref.watch(catalogApiProvider);
  final store = ref.watch(cacheStoreProvider);
  final repository = CachedRepository.summary(store, _categoriesKey(query, page), () => api.categories(query, page));
  try {
    await for (final s in repository.load()) {
      yield withData(s, CategoryList.fromJson(s.data));
    }
  } on ApiException catch (error) {
    // Offline, a search or filter not asked before is answered from the saved full list.
    final searchable = error.status == null && query != allCategories && page == 1;
    final saved = searchable
        ? await _savedPages(store, (p) => _categoriesKey(allCategories, p), (j) => CategoryList.fromJson(j).items)
        : null;
    if (saved == null) rethrow;
    final term = query.search.toLowerCase();
    final found = saved.$1
        .where(
          (c) =>
              c.name.toLowerCase().contains(term) &&
              (query.status == 'all' || c.isActive == (query.status == 'active')),
        )
        .toList();
    yield CacheSnapshot(data: CategoryList(found, found.length), syncedAt: saved.$2, fromServer: false);
  }
});

final materialsProvider = StreamProvider.autoDispose.family<CacheSnapshot<MaterialList>, (MaterialQuery, int)>((
  ref,
  request,
) async* {
  final (query, page) = request;
  ref.watch(isOnlineProvider);
  final api = ref.watch(catalogApiProvider);
  final store = ref.watch(cacheStoreProvider);
  final repository = CachedRepository.summary(store, _materialsKey(query, page), () => api.materials(query, page));
  try {
    await for (final s in repository.load()) {
      yield withData(s, MaterialList.fromJson(s.data));
    }
  } on ApiException catch (error) {
    final searchable = error.status == null && query != allMaterials && page == 1;
    final saved = searchable
        ? await _savedPages(store, (p) => _materialsKey(allMaterials, p), (j) => MaterialList.fromJson(j).items)
        : null;
    if (saved == null) rethrow;
    final term = query.search.toLowerCase();
    final found = saved.$1
        .where(
          (m) =>
              '${m.name} ${m.categoryName}'.toLowerCase().contains(term) &&
              (query.status == 'all' || m.isActive == (query.status == 'active')) &&
              (query.categoryId == null || m.categoryId == query.categoryId),
        )
        .toList();
    yield CacheSnapshot(data: MaterialList(found, found.length), syncedAt: saved.$2, fromServer: false);
  }
});

/// Every category, for the filter and the picker on the material form. Read from the server or the saved copy.
final categoryChoicesProvider = StreamProvider.autoDispose<CacheSnapshot<CategoryList>>((ref) {
  ref.watch(isOnlineProvider);
  final api = ref.watch(catalogApiProvider);
  final repository = CachedRepository.summary(
    ref.watch(cacheStoreProvider),
    'catalog.categories.choices',
    () => api.categories(allCategories, 1, limit: 100),
  );
  return repository.load().map((s) => withData(s, CategoryList.fromJson(s.data)));
});

final categoryProvider = StreamProvider.autoDispose.family<CacheSnapshot<Category>, String>((ref, id) {
  ref.watch(isOnlineProvider);
  final api = ref.watch(catalogApiProvider);
  final repository = CachedRepository.summary(
    ref.watch(cacheStoreProvider),
    'catalog.category.$id',
    () => api.category(id),
  );
  return repository.load().map((s) => withData(s, Category.fromJson(s.data)));
});

final materialProvider = StreamProvider.autoDispose.family<CacheSnapshot<Material>, String>((ref, id) {
  ref.watch(isOnlineProvider);
  final api = ref.watch(catalogApiProvider);
  final repository = CachedRepository.summary(
    ref.watch(cacheStoreProvider),
    'catalog.material.$id',
    () => api.material(id),
  );
  return repository.load().map((s) => withData(s, Material.fromJson(s.data)));
});

/// Units to pick from. Only a convenience, so a failure just means no suggestions.
final unitsProvider = FutureProvider.autoDispose<List<String>>((ref) async {
  try {
    return await ref.watch(catalogApiProvider).units();
  } on ApiException {
    return const [];
  }
});

/// After the server accepted a change. Category names also show on plot screens and the dashboard, so those are
/// asked again as well.
Future<void> catalogChanged(WidgetRef ref) async {
  final now = DateTime.now().subtract(const Duration(milliseconds: 1));
  await plotsChanged(ref);
  await ref.read(cacheStoreProvider).invalidatePrefix('catalog.', now);
  ref.invalidate(categoriesProvider);
  ref.invalidate(materialsProvider);
  ref.invalidate(categoryChoicesProvider);
  ref.invalidate(categoryProvider);
  ref.invalidate(materialProvider);
  ref.invalidate(unitsProvider);
}
