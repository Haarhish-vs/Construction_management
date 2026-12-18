import 'dart:async';

import 'package:flutter/material.dart' hide Material;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/network/connection.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_loader.dart';
import '../../core/widgets/cached_data_view.dart';
import '../../core/widgets/error_view.dart';
import '../catalog/catalog_providers.dart';
import '../plots/plot_widgets.dart';
import 'expense_models.dart';
import 'expense_pickers.dart';
import 'expense_providers.dart';
import 'expense_widgets.dart';

/// Every expense with its totals. With a [plotId] it is that plot's expenses, with the plot's own totals.
class ExpensesScreen extends ConsumerStatefulWidget {
  const ExpensesScreen({super.key, this.plotId, this.plotName});

  final String? plotId;
  final String? plotName;

  @override
  ConsumerState<ExpensesScreen> createState() => _ExpensesScreenState();
}

class _ExpensesScreenState extends ConsumerState<ExpensesScreen> {
  final _search = TextEditingController();
  Timer? _typing;
  late ExpenseQuery _query = (
    search: '',
    status: 'posted',
    plotId: widget.plotId,
    categoryId: null,
    materialId: null,
    from: null,
    to: null,
  );
  var _period = Period.all;
  var _pages = 1;
  String? _plotLabel;
  String? _categoryLabel;
  String? _materialLabel;

  @override
  void dispose() {
    _typing?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _show({
    String? search,
    String? status,
    Object? plotId = _keep,
    Object? categoryId = _keep,
    Object? materialId = _keep,
    Object? from = _keep,
    Object? to = _keep,
  }) => setState(() {
    _query = (
      search: search ?? _query.search,
      status: status ?? _query.status,
      plotId: identical(plotId, _keep) ? _query.plotId : plotId as String?,
      categoryId: identical(categoryId, _keep) ? _query.categoryId : categoryId as String?,
      materialId: identical(materialId, _keep) ? _query.materialId : materialId as String?,
      from: identical(from, _keep) ? _query.from : from as String?,
      to: identical(to, _keep) ? _query.to : to as String?,
    );
    _pages = 1;
  });

  void _typed(String text) {
    _typing?.cancel();
    _typing = Timer(const Duration(milliseconds: 400), () => _show(search: text.trim()));
  }

  void _refresh() {
    ref.read(connectionProvider.notifier).check();
    setState(() => _pages = 1);
    ref.invalidate(expensesProvider);
    ref.invalidate(expenseSummaryProvider);
  }

  Future<void> _choosePlot() async {
    final choice = await pickPlot(context, ref, includeAll: true);
    if (choice == null) return;
    setState(() => _plotLabel = choice.id == null ? null : choice.name);
    _show(plotId: choice.id);
  }

  Future<void> _chooseMaterial() async {
    final material = await pickMaterial(context, ref, categoryId: _query.categoryId, activeOnly: false);
    if (material == null) return;
    setState(() => _materialLabel = material.name);
    _show(materialId: material.id);
  }

  @override
  Widget build(BuildContext context) {
    final online = ref.watch(isOnlineProvider);
    final text = Theme.of(context).textTheme;
    final values = [for (var page = 1; page <= _pages; page++) ref.watch(expensesProvider((_query, page)))];
    final first = values.first;
    final last = values.last;
    final items = [for (final value in values) ...?value.value?.data.items];
    final total = first.value?.data.total ?? 0;
    final scope = (plotId: _query.plotId, from: _query.from, to: _query.to);
    final summary = ref.watch(expenseSummaryProvider(scope));
    final categories = ref.watch(categoryChoicesProvider).value?.data.items ?? const [];
    final today = summary.value?.data.asOf ?? isoDate(DateTime.now());
    final plotScoped = widget.plotId != null;

    final filtered = _query.categoryId != null || _query.materialId != null;
    final newPath = plotScoped ? '/expenses/new?plotId=${widget.plotId}' : '/expenses/new';

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 68,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(plotScoped ? 'Plot expenses' : 'Expenses'),
            Text(
              plotScoped ? (widget.plotName ?? '') : 'All plots and the company',
              style: text.bodySmall?.copyWith(color: AppColors.mutedOnNavy),
            ),
          ],
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: TextField(
              controller: _search,
              onChanged: _typed,
              textInputAction: TextInputAction.search,
              decoration: const InputDecoration(
                hintText: 'Search description, number, supplier or plot',
                prefixIcon: Icon(Icons.search),
              ),
            ),
          ),
          PeriodBar(
            period: _period,
            today: today,
            from: _query.from,
            to: _query.to,
            onChanged: (period, from, to) {
              setState(() => _period = period);
              final range = rangeOf(period, today, from: from, to: to);
              _show(from: range.from, to: range.to);
            },
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 4, 8, 0),
            child: Row(
              children: [
                for (final MapEntry(:key, :value) in expenseStatuses.entries)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(value),
                      selected: _query.status == key,
                      onSelected: (_) => _show(status: key),
                    ),
                  ),
              ],
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 0, 8, 0),
            child: Row(
              children: [
                if (!plotScoped)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: InputChip(
                      label: Text(
                        _query.plotId == null
                            ? 'Plot: all'
                            : _query.plotId == generalPlot
                            ? 'Plot: company'
                            : 'Plot: ${_plotLabel ?? 'chosen'}',
                      ),
                      onPressed: _choosePlot,
                      onDeleted: _query.plotId == null
                          ? null
                          : () {
                              setState(() => _plotLabel = null);
                              _show(plotId: null);
                            },
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: PopupMenuButton<String?>(
                    tooltip: 'Filter by category',
                    onSelected: (id) {
                      setState(() {
                        _categoryLabel = id == null ? null : categories.firstWhere((c) => c.id == id).name;
                        _materialLabel = null;
                      });
                      _show(categoryId: id, materialId: null);
                    },
                    itemBuilder: (context) => [
                      const PopupMenuItem(value: null, child: Text('All categories')),
                      for (final category in categories) PopupMenuItem(value: category.id, child: Text(category.name)),
                    ],
                    child: Chip(label: Text('Category: ${_categoryLabel ?? 'all'}')),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: InputChip(
                    label: Text('Material: ${_materialLabel ?? 'all'}'),
                    onPressed: _chooseMaterial,
                    onDeleted: _query.materialId == null
                        ? null
                        : () {
                            setState(() => _materialLabel = null);
                            _show(materialId: null);
                          },
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: CachedDataView<ExpenseList>(
              value: first,
              online: online,
              onRefresh: _refresh,
              builder: (context, data) => ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                children: [
                  if (summary.value case final snapshot?) ...[
                    TotalsCard(
                      summary: snapshot.data,
                      rangeLabel: _period == Period.custom && _query.from != null && _query.to != null
                          ? '${formatDate(_query.from!)} – ${formatDate(_query.to!)}'
                          : null,
                    ),
                    Theme(
                      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                      child: ExpansionTile(
                        tilePadding: EdgeInsets.zero,
                        title: Text(
                          plotScoped ? 'Category and material totals' : 'Category, material and plot totals',
                          style: text.titleSmall,
                        ),
                        subtitle: Text(
                          _query.from == null ? 'All dates' : 'For the chosen dates',
                          style: text.bodySmall,
                        ),
                        children: [
                          BreakdownSection(
                            summary: snapshot.data,
                            onPlot: (plot) {
                              setState(() => _plotLabel = plot.name);
                              _show(plotId: plot.plotId ?? generalPlot);
                            },
                          ),
                        ],
                      ),
                    ),
                  ] else if (summary.hasError)
                    ErrorView(error: summary.error!, onRetry: _refresh)
                  else
                    const Padding(padding: EdgeInsets.all(16), child: AppLoader()),
                  const SizedBox(height: 8),
                  Text(
                    total == 0
                        ? 'Expenses'
                        : '$total ${total == 1 ? 'expense' : 'expenses'} · ${formatMoney(data.amount)}'
                              '${filtered ? ' in the chosen category or material' : ''}',
                    style: text.titleSmall,
                  ),
                  const SizedBox(height: 8),
                  if (items.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        _query == allExpenses || _query.plotId == widget.plotId && _isPlain
                            ? 'No expenses yet.'
                            : 'Nothing matches.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  for (final expense in items) ...[ExpenseTile(expense), const SizedBox(height: 8)],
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
                AppButton(label: 'Add expense', onPressed: online ? () => context.push(newPath) : null),
              ],
            ),
          ),
        ],
      ),
    );
  }

  bool get _isPlain =>
      _query.search.isEmpty &&
      _query.status == 'posted' &&
      _query.categoryId == null &&
      _query.materialId == null &&
      _query.from == null;
}

// Marks a filter the caller did not mention, as opposed to one cleared with null.
const Object _keep = Object();
