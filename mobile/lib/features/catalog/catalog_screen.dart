import 'dart:async';

import 'package:flutter/material.dart' hide Material;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/network/connection.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_card.dart';
import '../../data/repositories/cached_repository.dart';
import '../../core/widgets/app_loader.dart';
import '../../core/widgets/cached_data_view.dart';
import '../../core/widgets/error_view.dart';
import '../plots/plot_widgets.dart';
import 'catalog_models.dart';
import 'catalog_providers.dart';

/// Categories and materials, the master lists used when adding expenses.
class CatalogScreen extends StatefulWidget {
  const CatalogScreen({super.key});

  @override
  State<CatalogScreen> createState() => _CatalogScreenState();
}

class _CatalogScreenState extends State<CatalogScreen> {
  var _materials = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Categories and materials')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Wrap(
              spacing: 8,
              children: [
                ChoiceChip(
                  label: const Text('Categories'),
                  selected: !_materials,
                  onSelected: (_) => setState(() => _materials = false),
                ),
                ChoiceChip(
                  label: const Text('Materials'),
                  selected: _materials,
                  onSelected: (_) => setState(() => _materials = true),
                ),
              ],
            ),
          ),
          Expanded(child: _materials ? const _MaterialsView() : const _CategoriesView()),
        ],
      ),
    );
  }
}

/// Search box, the state filter and the list with its paging, shared by both lists.
class _ListFrame<T> extends ConsumerStatefulWidget {
  const _ListFrame({
    super.key,
    required this.hint,
    required this.empty,
    required this.addLabel,
    required this.onAdd,
    required this.watchPage,
    required this.itemsOf,
    required this.totalOf,
    required this.card,
    required this.invalidate,
    this.extraFilter,
    this.headline,
  });

  final String hint, empty, addLabel;
  final VoidCallback onAdd;
  final AsyncValue<CacheSnapshot<Object>> Function(WidgetRef ref, String search, String status, int page) watchPage;
  final List<T> Function(Object data) itemsOf;
  final int Function(Object data) totalOf;
  final Widget Function(T item) card;
  final void Function(WidgetRef ref) invalidate;
  final Widget Function(void Function(void Function()) setState)? extraFilter;
  final String Function(int total)? headline;

  @override
  ConsumerState<_ListFrame<T>> createState() => _ListFrameState<T>();
}

class _ListFrameState<T> extends ConsumerState<_ListFrame<T>> {
  Timer? _typing;
  var _search = '';
  var _status = 'all';
  var _pages = 1;

  @override
  void dispose() {
    _typing?.cancel();
    super.dispose();
  }

  void _typed(String text) {
    _typing?.cancel();
    _typing = Timer(const Duration(milliseconds: 400), () {
      setState(() {
        _search = text.trim();
        _pages = 1;
      });
    });
  }

  void _refresh() {
    ref.read(connectionProvider.notifier).check();
    setState(() => _pages = 1);
    widget.invalidate(ref);
  }

  @override
  Widget build(BuildContext context) {
    final values = [for (var page = 1; page <= _pages; page++) widget.watchPage(ref, _search, _status, page)];
    final first = values.first;
    final last = values.last;
    final items = [for (final value in values) ...?value.value == null ? null : widget.itemsOf(value.value!.data)];
    final total = first.value == null ? 0 : widget.totalOf(first.value!.data);
    final online = ref.watch(isOnlineProvider);
    final text = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: TextField(
            onChanged: _typed,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(hintText: widget.hint, prefixIcon: const Icon(Icons.search)),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Wrap(
            spacing: 8,
            children: [
              for (final MapEntry(:key, :value) in catalogStatuses.entries)
                ChoiceChip(
                  label: Text(value),
                  selected: _status == key,
                  onSelected: (_) => setState(() {
                    _status = key;
                    _pages = 1;
                  }),
                ),
            ],
          ),
        ),
        if (widget.extraFilter != null) widget.extraFilter!(setState),
        if (widget.headline != null && first.value != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: Text(widget.headline!(total), style: text.bodySmall),
          ),
        Expanded(
          child: CachedDataView<Object>(
            value: first,
            online: online,
            onRefresh: _refresh,
            builder: (context, _) => ListView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              children: [
                if (items.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      _search.isEmpty && _status == 'all' ? widget.empty : 'Nothing matches.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                for (final item in items) ...[widget.card(item), const SizedBox(height: 8)],
                if (last.hasError && !last.isLoading)
                  ErrorView(error: last.error!, onRetry: _refresh)
                else if (last.value == null)
                  const AppLoader()
                else if (items.length < total) ...[
                  Text('Showing ${items.length} of $total', textAlign: TextAlign.center),
                  const SizedBox(height: 8),
                  AppButton.secondary(label: 'Load more', onPressed: () => setState(() => _pages++)),
                ],
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!online) const OfflineNote(),
              AppButton(label: widget.addLabel, onPressed: online ? widget.onAdd : null),
            ],
          ),
        ),
      ],
    );
  }
}

class _CategoriesView extends StatelessWidget {
  const _CategoriesView();

  @override
  Widget build(BuildContext context) => _ListFrame<Category>(
    hint: 'Search categories',
    empty: 'No categories yet.',
    addLabel: 'Add category',
    onAdd: () => context.push('/catalog/category/new'),
    headline: (total) => '$total expense ${total == 1 ? 'category' : 'categories'}',
    watchPage: (ref, search, status, page) => ref.watch(categoriesProvider(((search: search, status: status), page))),
    itemsOf: (data) => (data as CategoryList).items,
    totalOf: (data) => (data as CategoryList).total,
    invalidate: (ref) => ref.invalidate(categoriesProvider),
    card: (category) => _CategoryCard(category),
  );
}

class _CategoryCard extends StatelessWidget {
  const _CategoryCard(this.category);

  final Category category;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final muted = !category.isActive;
    return AppCard(
      onTap: () => context.push('/catalog/category/${category.id}'),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(category.name, style: text.titleMedium?.copyWith(color: muted ? AppColors.muted : null)),
                Text(
                  [
                    categoryTypes[category.type],
                    if (category.materialCount > 0)
                      '${category.materialCount} ${category.materialCount == 1 ? 'material' : 'materials'}',
                  ].join(' · '),
                  style: text.bodySmall,
                ),
              ],
            ),
          ),
          if (muted) const StatusPill('inactive', {'inactive': 'Inactive'}) else const Text('Edit'),
        ],
      ),
    );
  }
}

class _MaterialsView extends ConsumerStatefulWidget {
  const _MaterialsView();

  @override
  ConsumerState<_MaterialsView> createState() => _MaterialsViewState();
}

class _MaterialsViewState extends ConsumerState<_MaterialsView> {
  String? _category;

  @override
  Widget build(BuildContext context) {
    final categories = ref.watch(categoryChoicesProvider).value?.data.items ?? const <Category>[];
    return _ListFrame<Material>(
      // A new frame, and so page 1, whenever the category changes.
      key: ValueKey(_category),
      hint: 'Search materials',
      empty: 'No materials yet.',
      addLabel: 'Add material',
      onAdd: () => context.push('/catalog/material/new'),
      watchPage: (ref, search, status, page) =>
          ref.watch(materialsProvider(((search: search, status: status, categoryId: _category), page))),
      itemsOf: (data) => (data as MaterialList).items,
      totalOf: (data) => (data as MaterialList).total,
      invalidate: (ref) => ref.invalidate(materialsProvider),
      extraFilter: (_) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: DropdownButton<String>(
          value: categories.any((c) => c.id == _category) ? _category : '',
          isExpanded: true,
          underline: const SizedBox(),
          onChanged: (value) => setState(() => _category = value == '' ? null : value),
          items: [
            const DropdownMenuItem(value: '', child: Text('All categories')),
            for (final category in categories) DropdownMenuItem(value: category.id, child: Text(category.name)),
          ],
        ),
      ),
      card: (material) => _MaterialCard(material),
    );
  }
}

class _MaterialCard extends StatelessWidget {
  const _MaterialCard(this.material);

  final Material material;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return AppCard(
      onTap: () => context.push('/catalog/material/${material.id}'),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  material.name,
                  style: text.titleMedium?.copyWith(color: material.isActive ? null : AppColors.muted),
                ),
                // As on the reference screen: "Cement · bags".
                Text([material.categoryName, ?material.unit].join(' · '), style: text.bodySmall),
                if (!material.categoryActive) Text('Its category is inactive', style: text.labelSmall),
              ],
            ),
          ),
          if (!material.isActive) const StatusPill('inactive', {'inactive': 'Inactive'}) else const Text('Edit'),
        ],
      ),
    );
  }
}
