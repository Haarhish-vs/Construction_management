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
import '../expenses/expense_models.dart' show isoDate;
import '../expenses/expense_widgets.dart';
import '../plots/plot_providers.dart';
import '../plots/plot_widgets.dart';
import 'labour_models.dart';
import 'labour_providers.dart';
import 'labour_widgets.dart';

/// Attendance days, newest first, filtered by status, plot and dates. Each shows the attendance and the wages.
class DaysScreen extends ConsumerStatefulWidget {
  const DaysScreen({super.key, this.plotId});

  final String? plotId;

  @override
  ConsumerState<DaysScreen> createState() => _DaysScreenState();
}

class _DaysScreenState extends ConsumerState<DaysScreen> {
  late String? _plotId = widget.plotId;
  String? _plotName;
  var _status = 'all';
  var _period = Period.all;
  String? _from, _to;
  var _pages = 1;

  DayQuery get _query => (status: _status, plotId: _plotId, from: _from, to: _to);

  void _refresh() {
    ref.read(connectionProvider.notifier).check();
    setState(() => _pages = 1);
    ref.invalidate(daysProvider);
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
    final values = [for (var page = 1; page <= _pages; page++) ref.watch(daysProvider((_query, page)))];
    final first = values.first;
    final last = values.last;
    final items = [for (final v in values) ...?v.value?.data.items];
    final list = first.value?.data;
    final total = list?.total ?? 0;
    final online = ref.watch(isOnlineProvider);
    final text = Theme.of(context).textTheme;
    final today = isoDate(DateTime.now());
    final name = _plotId == null ? null : (_plotName ?? ref.watch(plotProvider(_plotId!)).value?.data.plot.name);
    return Scaffold(
      appBar: AppBar(title: const Text('Attendance days')),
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
                for (final MapEntry(:key, :value) in dayStatuses.entries)
                  ChoiceChip(
                    label: Text(value),
                    selected: _status == key,
                    onSelected: (_) => setState(() {
                      _status = key;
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
            child: CachedDataView<DayList>(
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
                                Text('Posted wages', style: text.bodySmall),
                                Text(formatMoney(list.wages), style: text.titleLarge),
                              ],
                            ),
                          ),
                          Text('Paid ${formatMoney(list.paid)}', style: text.bodySmall),
                        ],
                      ),
                    ),
                  const SizedBox(height: 8),
                  if (items.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Text('No attendance days match.', textAlign: TextAlign.center),
                    ),
                  for (final day in items) ...[_DayCard(day), const SizedBox(height: 8)],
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
                AppButton(
                  label: 'Mark attendance',
                  onPressed: online
                      ? () => context.push('/parties/labour/attendance${_plotId == null ? '' : '?plotId=$_plotId'}')
                      : null,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DayCard extends StatelessWidget {
  const _DayCard(this.day);

  final LabourDayRow day;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return AppCard(
      onTap: () => context.push('/parties/labour/days/${day.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text('${formatDate(day.date)} · ${day.plotName}', style: text.titleSmall)),
              if (day.status != 'posted') StatusPill(day.status, dayStatusLabels),
            ],
          ),
          Text(day.counts, style: text.bodySmall),
          Row(
            children: [
              Expanded(
                child: Text(
                  [termLabels[day.paymentTerms] ?? day.paymentTerms, if (day.isPosted) day.paymentLabel].join(' · '),
                  style: text.bodySmall,
                ),
              ),
              Text(formatMoney(day.total), style: text.titleSmall),
            ],
          ),
        ],
      ),
    );
  }
}
