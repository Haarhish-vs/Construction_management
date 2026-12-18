import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/network/connection.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/app_loader.dart';
import '../../core/widgets/cached_data_view.dart';
import '../../core/widgets/error_view.dart';
import '../plots/plot_widgets.dart';
import 'labour_models.dart';
import 'labour_providers.dart';
import 'labour_widgets.dart';

/// The worker list on the Parties tab, with search, status, plot and "owed" filters and the wages owed in total.
class WorkersView extends ConsumerStatefulWidget {
  const WorkersView({super.key});

  @override
  ConsumerState<WorkersView> createState() => _WorkersViewState();
}

class _WorkersViewState extends ConsumerState<WorkersView> {
  Timer? _typing;
  WorkerQuery _query = allWorkers;
  String? _plotName;
  var _pages = 1;

  @override
  void dispose() {
    _typing?.cancel();
    super.dispose();
  }

  void _show(WorkerQuery query) => setState(() {
    _query = query;
    _pages = 1;
  });

  void _typed(String text) {
    _typing?.cancel();
    _typing = Timer(
      const Duration(milliseconds: 400),
      () => _show((search: text.trim(), status: _query.status, plotId: _query.plotId, owed: _query.owed)),
    );
  }

  Future<void> _choosePlot() async {
    final choice = await pickLabourPlot(context, ref, includeAll: true);
    if (choice == null || !mounted) return;
    _plotName = choice.id == null ? null : choice.name;
    _show((search: _query.search, status: _query.status, plotId: choice.id, owed: _query.owed));
  }

  void _refresh() {
    ref.read(connectionProvider.notifier).check();
    setState(() => _pages = 1);
    ref.invalidate(workersProvider);
  }

  @override
  Widget build(BuildContext context) {
    final values = [for (var page = 1; page <= _pages; page++) ref.watch(workersProvider((_query, page)))];
    final first = values.first;
    final last = values.last;
    final items = [for (final value in values) ...?value.value?.data.items];
    final list = first.value?.data;
    final total = list?.total ?? 0;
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
            decoration: const InputDecoration(hintText: 'Search name, phone or skill', prefixIcon: Icon(Icons.search)),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Wrap(
            spacing: 8,
            children: [
              for (final MapEntry(:key, :value) in workerStatuses.entries)
                ChoiceChip(
                  label: Text(value),
                  selected: _query.status == key,
                  onSelected: (_) =>
                      _show((search: _query.search, status: key, plotId: _query.plotId, owed: _query.owed)),
                ),
              FilterChip(
                label: const Text('Wages owed'),
                selected: _query.owed,
                onSelected: (value) =>
                    _show((search: _query.search, status: _query.status, plotId: _query.plotId, owed: value)),
              ),
              InputChip(
                label: Text(_query.plotId == null ? 'All plots' : 'Plot: ${_plotName ?? ''}'),
                onPressed: _choosePlot,
                onDeleted: _query.plotId == null
                    ? null
                    : () => _show((search: _query.search, status: _query.status, plotId: null, owed: _query.owed)),
              ),
            ],
          ),
        ),
        Expanded(
          child: CachedDataView<WorkerList>(
            value: first,
            online: online,
            onRefresh: _refresh,
            builder: (context, _) => ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              children: [
                if (list != null)
                  AppCard(
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Wages owed to workers', style: text.bodySmall),
                              Text(formatMoney(list.unpaid), style: text.titleLarge),
                            ],
                          ),
                        ),
                        Text('$total ${total == 1 ? 'worker' : 'workers'}', style: text.bodySmall),
                      ],
                    ),
                  ),
                const SizedBox(height: 8),
                if (items.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      _query == allWorkers ? 'No workers yet.' : 'No workers match.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                for (final worker in items) ...[_WorkerCard(worker), const SizedBox(height: 8)],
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
              AppButton.secondary(label: 'Labour dashboard', onPressed: () => context.push('/parties/labour')),
              const SizedBox(height: 8),
              AppButton(
                label: 'Add worker',
                onPressed: online ? () => context.push('/parties/labour/workers/new') : null,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _WorkerCard extends StatelessWidget {
  const _WorkerCard(this.worker);

  final Worker worker;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return AppCard(
      onTap: () => context.push('/parties/labour/workers/${worker.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(worker.name, style: text.titleMedium)),
              if (!worker.isActive) const StatusPill('inactive', {'inactive': 'Inactive'}),
            ],
          ),
          Text(
            [
              worker.plotName,
              worker.skill ?? 'Worker',
              worker.hasNoRate ? 'wage typed daily' : '${formatMoney(worker.dailyWage)} a day',
            ].join(' · '),
            style: text.bodySmall,
          ),
          Text(
            worker.isOwed ? 'Owed ${formatMoney(worker.unpaid)}' : 'Nothing owed',
            style: worker.isOwed ? text.titleSmall : text.bodySmall,
          ),
        ],
      ),
    );
  }
}
