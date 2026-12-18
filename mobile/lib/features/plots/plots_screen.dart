import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/network/connection.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/app_loader.dart';
import '../../core/widgets/cached_data_view.dart';
import '../../core/widgets/error_view.dart';
import 'plot_models.dart';
import 'plot_providers.dart';
import 'plot_widgets.dart';

class PlotsScreen extends ConsumerStatefulWidget {
  const PlotsScreen({super.key});

  @override
  ConsumerState<PlotsScreen> createState() => _PlotsScreenState();
}

class _PlotsScreenState extends ConsumerState<PlotsScreen> {
  final _search = TextEditingController();
  Timer? _typing;
  PlotQuery _query = allPlots;
  var _pages = 1;

  @override
  void dispose() {
    _typing?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _show(PlotQuery query) => setState(() {
    _query = query;
    _pages = 1;
  });

  // Asked once typing pauses, not on every letter.
  void _typed(String text) {
    _typing?.cancel();
    _typing = Timer(const Duration(milliseconds: 400), () {
      _show((search: text.trim(), status: _query.status, project: _query.project));
    });
  }

  void _refresh() {
    ref.read(connectionProvider.notifier).check();
    setState(() => _pages = 1);
    ref.invalidate(plotsProvider);
  }

  @override
  Widget build(BuildContext context) {
    final values = [for (var page = 1; page <= _pages; page++) ref.watch(plotsProvider((_query, page)))];
    final first = values.first;
    final last = values.last;
    final items = [for (final value in values) ...?value.value?.data.items];
    final total = first.value?.data.total ?? 0;
    final active = first.value?.data.active;
    final online = ref.watch(isOnlineProvider);
    final text = Theme.of(context).textTheme;

    Widget chip(String? status, String label) => Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Text(label),
        selected: _query.status == status,
        onSelected: (_) => _show((search: _query.search, status: status, project: _query.project)),
      ),
    );

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 68,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Plots'),
            if (active != null)
              Text(
                '$active active ${active == 1 ? 'plot' : 'plots'}',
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
                hintText: 'Search plot, owner, phone or place',
                prefixIcon: Icon(Icons.search),
              ),
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
            child: Row(
              children: [
                chip(null, 'All'),
                for (final MapEntry(:key, :value) in plotStatuses.entries) chip(key, value),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: DropdownButton<String>(
              value: _query.project ?? '',
              isExpanded: true,
              underline: const SizedBox(),
              onChanged: (value) =>
                  _show((search: _query.search, status: _query.status, project: value == '' ? null : value)),
              items: [
                const DropdownMenuItem(value: '', child: Text('Any project')),
                const DropdownMenuItem(value: 'any', child: Text('Has a project')),
                const DropdownMenuItem(value: 'none', child: Text('No project yet')),
                for (final MapEntry(:key, :value) in projectStatuses.entries)
                  DropdownMenuItem(value: key, child: Text('Project: $value')),
              ],
            ),
          ),
          Expanded(
            child: CachedDataView<PlotList>(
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
                        _query == allPlots ? 'No plots yet.' : 'No plots match.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  for (final plot in items) ...[_PlotCard(plot), const SizedBox(height: 8)],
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
                AppButton(label: 'Add plot', onPressed: online ? () => context.go('/plots/new') : null),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PlotCard extends StatelessWidget {
  const _PlotCard(this.plot);

  final Plot plot;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    Widget figure(String label, String? amount) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: text.bodySmall),
          Text(amount == null ? 'Not set' : formatMoney(amount), style: text.titleMedium),
        ],
      ),
    );
    final project = plot.projectStatus;
    final percent = plot.progressPercent;
    return AppCard(
      onTap: () => context.go('/plots/${plot.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(plot.name, style: text.titleMedium)),
              StatusPill(plot.status, plotStatuses),
            ],
          ),
          Text([plot.owner.name, ?plot.location].join(' · '), style: text.bodySmall),
          const SizedBox(height: 8),
          Row(
            children: [
              figure('Spent', plot.spent),
              figure('Budget', plot.constructionBudget == '0.00' ? null : plot.constructionBudget),
            ],
          ),
          if (project != null) ...[
            const SizedBox(height: 8),
            Text(
              ['Project: ${projectStatuses[project]}', if (percent != null) '$percent%'].join(' · '),
              style: text.labelSmall,
            ),
            if (percent != null) ...[const SizedBox(height: 4), ProgressLine(percent)],
          ],
        ],
      ),
    );
  }
}
