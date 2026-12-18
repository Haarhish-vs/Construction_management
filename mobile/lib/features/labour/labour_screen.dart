import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/network/connection.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/cached_data_view.dart';
import '../expenses/expense_models.dart' show isoDate;
import '../expenses/expense_widgets.dart';
import '../plots/plot_providers.dart';
import '../plots/plot_widgets.dart' show OfflineNote;
import 'labour_models.dart';
import 'labour_providers.dart';
import 'labour_widgets.dart';

/// Labour for every plot, or for one plot ([plotId]): workers, today's attendance, wages paid and unpaid, and a
/// comparison by plot (or by worker, on one plot). Every figure is the server's.
class LabourScreen extends ConsumerStatefulWidget {
  const LabourScreen({super.key, this.plotId});

  final String? plotId;

  @override
  ConsumerState<LabourScreen> createState() => _LabourScreenState();
}

class _LabourScreenState extends ConsumerState<LabourScreen> {
  late String? _plotId = widget.plotId;
  String? _plotName;
  var _period = Period.all;
  String? _from, _to;

  LabourScope get _scope => (plotId: _plotId, from: _from, to: _to);

  Future<void> _choosePlot() async {
    final choice = await pickLabourPlot(context, ref, includeAll: true);
    if (choice == null || !mounted) return;
    setState(() {
      _plotId = choice.id;
      _plotName = choice.id == null ? null : choice.name;
    });
  }

  void _refresh() {
    ref.read(connectionProvider.notifier).check();
    ref.invalidate(labourSummaryProvider);
    ref.invalidate(workersProvider);
  }

  String _periodTitle() => switch (_period) {
    Period.all => 'Wages · all time',
    Period.today => 'Wages · today',
    Period.month => 'Wages · this month',
    Period.custom => 'Wages · chosen dates',
  };

  @override
  Widget build(BuildContext context) {
    final online = ref.watch(isOnlineProvider);
    final value = ref.watch(labourSummaryProvider(_scope));
    final text = Theme.of(context).textTheme;
    final today = isoDate(DateTime.now());
    final name = _plotId == null ? null : (_plotName ?? ref.watch(plotProvider(_plotId!)).value?.data.plot.name);
    return Scaffold(
      appBar: AppBar(title: Text(name == null ? 'Labour' : 'Labour · $name')),
      body: Column(
        children: [
          PeriodBar(
            period: _period,
            today: today,
            from: _from,
            to: _to,
            onChanged: (period, from, to) {
              final range = rangeOf(period, today, from: from, to: to);
              setState(() {
                _period = period;
                _from = range.from;
                _to = range.to;
              });
            },
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
            child: Align(
              alignment: Alignment.centerLeft,
              child: InputChip(
                label: Text(name == null ? 'All plots' : 'Plot: $name'),
                onPressed: _choosePlot,
                onDeleted: _plotId == null ? null : () => setState(() => _plotId = null),
              ),
            ),
          ),
          Expanded(
            child: CachedDataView<LabourSummary>(
              value: value,
              online: online,
              onRefresh: _refresh,
              builder: (context, summary) => ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                children: [
                  AppCard(
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Workers', style: text.bodySmall),
                              Text('${summary.activeWorkers} active', style: text.titleLarge),
                            ],
                          ),
                        ),
                        Text('of ${summary.totalWorkers}', style: text.bodySmall),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text("Today's attendance", style: text.titleSmall),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            _Count('Present', summary.today.totals.full),
                            _Count('Half day', summary.today.totals.half),
                            _Count('Absent', summary.today.totals.absent),
                            _Count('Not marked', summary.today.notMarked),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  WageTotalsCard(title: _periodTitle(), totals: summary.range),
                  const SizedBox(height: 8),
                  AppCard(
                    child: Row(
                      children: [
                        Expanded(child: Text('This month', style: text.bodySmall)),
                        Text(formatMoney(summary.thisMonth.wages), style: text.titleSmall),
                        const SizedBox(width: 16),
                        Text('Unpaid ${formatMoney(summary.thisMonth.unpaid)}', style: text.bodySmall),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (_plotId == null) ...[
                    Text('Plot-wise labour', style: text.titleMedium),
                    const SizedBox(height: 8),
                    if (summary.byPlot.isEmpty) const Text('No attendance has been posted yet.'),
                    for (final plot in summary.byPlot) ...[
                      AppCard(
                        onTap: () => setState(() {
                          _plotId = plot.plotId;
                          _plotName = plot.plotName;
                        }),
                        child: _Breakdown(plot.plotName, plot.totals),
                      ),
                      const SizedBox(height: 8),
                    ],
                  ] else ...[
                    Text('Worker-wise wages', style: text.titleMedium),
                    const SizedBox(height: 8),
                    if (summary.byWorker.isEmpty) const Text('No attendance has been posted on this plot yet.'),
                    for (final worker in summary.byWorker) ...[
                      AppCard(
                        onTap: () => context.push('/parties/labour/workers/${worker.workerId}'),
                        child: _Breakdown(worker.name, worker.totals),
                      ),
                      const SizedBox(height: 8),
                    ],
                    const SizedBox(height: 8),
                    _PlotWorkers(plotId: _plotId!, online: online),
                  ],
                  const SizedBox(height: 16),
                  AppButton(
                    label: 'Mark attendance',
                    onPressed: online
                        ? () => context.push('/parties/labour/attendance${_plotId == null ? '' : '?plotId=$_plotId'}')
                        : null,
                  ),
                  const SizedBox(height: 8),
                  AppButton.secondary(
                    label: 'Attendance days',
                    onPressed: () => context.push('/parties/labour/days${_plotId == null ? '' : '?plotId=$_plotId'}'),
                  ),
                  const SizedBox(height: 8),
                  AppButton.secondary(
                    label: 'Daily and monthly wages',
                    onPressed: () => context.push('/parties/labour/wages${_plotId == null ? '' : '?plotId=$_plotId'}'),
                  ),
                  const SizedBox(height: 8),
                  AppButton.secondary(
                    label: 'Wage payments',
                    onPressed: () =>
                        context.push('/parties/labour/payments${_plotId == null ? '' : '?plotId=$_plotId'}'),
                  ),
                  if (!online) ...[const SizedBox(height: 8), const OfflineNote()],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Count extends StatelessWidget {
  const _Count(this.label, this.value);

  final String label;
  final int value;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('$value', style: text.titleLarge),
          Text(label, style: text.bodySmall),
        ],
      ),
    );
  }
}

class _Breakdown extends StatelessWidget {
  const _Breakdown(this.name, this.totals);

  final String name;
  final Totals totals;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: Text(name, style: text.titleSmall)),
            Text(formatMoney(totals.wages), style: text.titleSmall),
          ],
        ),
        Text(
          '${daysText(totals.days)} · Paid ${formatMoney(totals.paid)} · Unpaid ${formatMoney(totals.unpaid)}',
          style: text.bodySmall,
        ),
      ],
    );
  }
}

/// The workers assigned to one plot, with ways to add or assign more.
class _PlotWorkers extends ConsumerWidget {
  const _PlotWorkers({required this.plotId, required this.online});

  final String plotId;
  final bool online;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final query = (search: '', status: 'active', plotId: plotId, owed: false);
    final workers = ref.watch(workersProvider((query, 1))).value?.data;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Workers on this plot', style: text.titleMedium),
        const SizedBox(height: 8),
        if (workers != null && workers.items.isEmpty) const Text('No workers are assigned to this plot yet.'),
        for (final worker in workers?.items ?? const <Worker>[]) ...[
          AppCard(
            onTap: () => context.push('/parties/labour/workers/${worker.id}'),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(worker.name, style: text.titleSmall),
                      Text(
                        [
                          worker.skill ?? 'Worker',
                          worker.hasNoRate ? 'wage typed daily' : '${formatMoney(worker.dailyWage)} a day',
                        ].join(' · '),
                        style: text.bodySmall,
                      ),
                    ],
                  ),
                ),
                if (worker.isOwed) Text('Owed ${formatMoney(worker.unpaid)}', style: text.bodySmall),
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],
        AppButton.secondary(
          label: 'Add worker to this plot',
          onPressed: online ? () => context.push('/parties/labour/workers/new?plotId=$plotId') : null,
        ),
        const SizedBox(height: 8),
        AppButton.secondary(
          label: 'Assign an existing worker',
          onPressed: online ? () => context.push('/parties/labour/assign?plotId=$plotId') : null,
        ),
      ],
    );
  }
}
