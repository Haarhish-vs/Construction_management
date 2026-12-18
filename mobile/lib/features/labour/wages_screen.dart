import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/connection.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/app_loader.dart';
import '../../core/widgets/cached_data_view.dart';
import '../../core/widgets/error_view.dart';
import '../expenses/expense_models.dart' show isoDate;
import '../expenses/expense_widgets.dart';
import '../plots/plot_providers.dart';
import '../plots/plot_widgets.dart';
import 'labour_models.dart';
import 'labour_providers.dart';
import 'labour_widgets.dart';

/// Wages day by day or month by month, with what was paid, what is unpaid and the running total.
class WagesScreen extends ConsumerStatefulWidget {
  const WagesScreen({super.key, this.plotId});

  final String? plotId;

  @override
  ConsumerState<WagesScreen> createState() => _WagesScreenState();
}

class _WagesScreenState extends ConsumerState<WagesScreen> {
  late String? _plotId = widget.plotId;
  String? _plotName;
  var _by = 'day';
  var _period = Period.all;
  String? _from, _to;
  var _pages = 1;

  WageQuery get _query => (by: _by, plotId: _plotId, from: _from, to: _to);

  void _refresh() {
    ref.read(connectionProvider.notifier).check();
    setState(() => _pages = 1);
    ref.invalidate(wagesProvider);
  }

  Future<void> _choosePlot() async {
    final choice = await pickLabourPlot(context, ref, includeAll: true);
    if (choice == null || !mounted) return;
    setState(() {
      _plotId = choice.id;
      _plotName = choice.id == null ? null : choice.name;
      _pages = 1;
    });
  }

  @override
  Widget build(BuildContext context) {
    final values = [for (var page = 1; page <= _pages; page++) ref.watch(wagesProvider((_query, page)))];
    final first = values.first;
    final last = values.last;
    final items = [for (final v in values) ...?v.value?.data.items];
    final total = first.value?.data.total ?? 0;
    final online = ref.watch(isOnlineProvider);
    final text = Theme.of(context).textTheme;
    final today = isoDate(DateTime.now());
    final name = _plotId == null ? null : (_plotName ?? ref.watch(plotProvider(_plotId!)).value?.data.plot.name);
    return Scaffold(
      appBar: AppBar(title: const Text('Daily and monthly wages')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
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
                _pages = 1;
              });
            },
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
            child: Wrap(
              spacing: 8,
              children: [
                for (final MapEntry(:key, :value) in const {'day': 'Daily', 'month': 'Monthly'}.entries)
                  ChoiceChip(
                    label: Text(value),
                    selected: _by == key,
                    onSelected: (_) => setState(() {
                      _by = key;
                      _pages = 1;
                    }),
                  ),
                InputChip(
                  label: Text(name == null ? 'All plots' : 'Plot: $name'),
                  onPressed: _choosePlot,
                  onDeleted: _plotId == null
                      ? null
                      : () => setState(() {
                          _plotId = null;
                          _pages = 1;
                        }),
                ),
              ],
            ),
          ),
          Expanded(
            child: CachedDataView<WageList>(
              value: first,
              online: online,
              onRefresh: _refresh,
              builder: (context, _) => ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                children: [
                  if (items.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Text('No wages posted for this selection.', textAlign: TextAlign.center),
                    ),
                  for (final row in items) ...[
                    AppCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  _by == 'month' ? monthLabel(row.period) : formatDate(row.period),
                                  style: text.titleSmall,
                                ),
                              ),
                              Text(formatMoney(row.totals.wages), style: text.titleSmall),
                            ],
                          ),
                          Text(
                            'Present ${row.totals.full} · Half ${row.totals.half} · Absent ${row.totals.absent} · '
                            '${daysText(row.totals.days)}',
                            style: text.bodySmall,
                          ),
                          Text(
                            'Paid ${formatMoney(row.totals.paid)} · Unpaid ${formatMoney(row.totals.unpaid)} · '
                            'Total so far ${formatMoney(row.cumulative)}',
                            style: text.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  if (last.hasError && !last.isLoading)
                    ErrorView(error: last.error!, onRetry: _refresh)
                  else if (last.value == null)
                    const AppLoader()
                  else if (items.length < total) ...[
                    Text('Showing ${items.length} of $total', textAlign: TextAlign.center),
                    const SizedBox(height: 8),
                    AppButton.secondary(label: 'Load more', onPressed: () => setState(() => _pages++)),
                  ],
                  if (!online) const OfflineNote(),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
