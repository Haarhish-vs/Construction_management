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
import '../suppliers/supplier_models.dart' show methodLabels;
import 'labour_models.dart';
import 'labour_providers.dart';
import 'labour_widgets.dart';

/// Every wage payment made, newest first, filtered by status, plot and payment dates.
class WagePaymentsScreen extends ConsumerStatefulWidget {
  const WagePaymentsScreen({super.key, this.plotId});

  final String? plotId;

  @override
  ConsumerState<WagePaymentsScreen> createState() => _WagePaymentsScreenState();
}

class _WagePaymentsScreenState extends ConsumerState<WagePaymentsScreen> {
  late String? _plotId = widget.plotId;
  String? _plotName;
  var _status = 'posted';
  var _period = Period.all;
  String? _from, _to;
  var _pages = 1;

  WagePaymentQuery get _query => (status: _status, workerId: null, plotId: _plotId, from: _from, to: _to);

  void _refresh() {
    ref.read(connectionProvider.notifier).check();
    setState(() => _pages = 1);
    ref.invalidate(wagePaymentsProvider);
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
    final values = [for (var page = 1; page <= _pages; page++) ref.watch(wagePaymentsProvider((_query, page)))];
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
      appBar: AppBar(title: const Text('Wage payments')),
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
                for (final MapEntry(:key, :value) in wagePaymentStatuses.entries)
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
            child: CachedDataView<WagePaymentList>(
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
                          Expanded(child: Text('Total of these payments', style: text.bodySmall)),
                          Text(formatMoney(list.amount), style: text.titleLarge),
                        ],
                      ),
                    ),
                  const SizedBox(height: 8),
                  if (items.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Text('No wage payments match.', textAlign: TextAlign.center),
                    ),
                  for (final p in items) ...[
                    AppCard(
                      onTap: () => context.push('/parties/labour/payments/${p.id}'),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('${formatDate(p.date)} · ${p.who}', style: text.titleSmall),
                                Text(
                                  '${p.accountName} · ${methodLabels[p.method] ?? p.method} · '
                                  '${p.dayCount} ${p.dayCount == 1 ? 'day' : 'days'}',
                                  style: text.bodySmall,
                                ),
                              ],
                            ),
                          ),
                          Text(formatMoney(p.amount), style: text.titleSmall),
                          if (p.status != 'posted') ...[
                            const SizedBox(width: 8),
                            StatusPill(p.status, wagePaymentStatusLabels),
                          ],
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
