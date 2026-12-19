import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/network/connection.dart';
import '../../core/widgets/cached_data_view.dart';
import '../expenses/expense_models.dart';
import '../expenses/expense_providers.dart';
import 'report_models.dart';
import 'report_providers.dart';
import 'report_widgets.dart';

const expenseReportViews = {
  'dates': 'By date',
  'plots': 'By plot',
  'categories': 'By category',
  'materials': 'By material',
  'company': 'Company',
};

/// Expense reports on the expense date, paid or unpaid, without cancelled bills: by day or month, by plot, by category,
/// by material, and the company's own (no plot) expenses. Each figure is the one the Expenses screens already show.
class ExpenseReportsScreen extends ConsumerStatefulWidget {
  const ExpenseReportsScreen({super.key, this.view = 'dates'});

  final String view;

  @override
  ConsumerState<ExpenseReportsScreen> createState() => _ExpenseReportsScreenState();
}

class _ExpenseReportsScreenState extends ConsumerState<ExpenseReportsScreen> {
  late var _view = expenseReportViews.containsKey(widget.view) ? widget.view : 'dates';
  var _range = const ReportRange();
  String? _plotId, _plotName;
  var _by = 'day';

  String? get _plot => _view == 'company' ? 'general' : _plotId;

  void _refresh() {
    ref.read(connectionProvider.notifier).check();
    ref.invalidate(expenseSummaryProvider);
    ref.invalidate(expenseSeriesProvider);
  }

  @override
  Widget build(BuildContext context) {
    final online = ref.watch(isOnlineProvider);
    final dates = _range.dates;
    final timeline = _view == 'dates' || _view == 'company';
    return Scaffold(
      appBar: AppBar(title: const Text('Expense reports')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
            child: Row(
              children: [
                for (final MapEntry(:key, value: label) in expenseReportViews.entries)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(label),
                      selected: _view == key,
                      onSelected: (_) => setState(() => _view = key),
                    ),
                  ),
              ],
            ),
          ),
          ReportFilters(
            range: _range,
            onRange: (value) => setState(() => _range = value),
            showPlot: _view != 'company',
            plotId: _plotId,
            plotName: _plotName,
            onPlot: (id, name) => setState(() {
              _plotId = id;
              _plotName = name;
            }),
          ),
          if (timeline)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Row(
                children: [
                  for (final (key, label) in [('day', 'Daily'), ('month', 'Monthly')])
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(label),
                        selected: _by == key,
                        onSelected: (_) => setState(() => _by = key),
                      ),
                    ),
                ],
              ),
            ),
          Expanded(child: timeline ? _timeline(online, dates) : _summary(online, dates)),
        ],
      ),
    );
  }

  Widget _timeline(bool online, ({String? from, String? to}) dates) {
    final series = ref.watch(expenseSeriesProvider((by: _by, plotId: _plot, from: dates.from, to: dates.to)));
    return CachedDataView<ExpenseSeries>(
      value: series,
      online: online,
      onRefresh: _refresh,
      builder: (context, data) {
        final summary = _view == 'company'
            ? ref.watch(expenseSummaryProvider((plotId: 'general', from: dates.from, to: dates.to))).value?.data
            : null;
        return ListView(
          padding: const EdgeInsets.only(bottom: 16),
          children: [
            ReportFigures([ReportFigure('Total', rupees(data.total)), ReportFigure('Bills', '${data.count}')]),
            ReportHeading(_by == 'day' ? 'Day by day' : 'Month by month'),
            ReportTable(
              headers: [_by == 'day' ? 'Day' : 'Month', 'Bills', 'Amount'],
              rows: [
                for (final p in data.items) [periodName(p.period), '${p.count}', rupees(p.amount)],
              ],
              totals: ['Total', '${data.count}', rupees(data.total)],
              firstWidth: 150,
              cellWidth: 110,
            ),
            if (summary != null) ...[const ReportHeading('By category'), _categories(summary)],
          ],
        );
      },
    );
  }

  Widget _categories(ExpenseSummary summary) => ReportTable(
    headers: const ['Category', 'Bills', 'Amount'],
    rows: [
      for (final c in summary.byCategory) [c.name, '${c.count}', rupees(c.amount)],
    ],
    totals: ['Total', '${summary.count}', rupees(summary.range)],
    firstWidth: 150,
    cellWidth: 110,
  );

  Widget _summary(bool online, ({String? from, String? to}) dates) {
    final value = ref.watch(expenseSummaryProvider((plotId: _plot, from: dates.from, to: dates.to)));
    return CachedDataView<ExpenseSummary>(
      value: value,
      online: online,
      onRefresh: _refresh,
      builder: (context, data) => ListView(
        padding: const EdgeInsets.only(bottom: 16),
        children: [
          ReportFigures([
            ReportFigure('In this period', rupees(data.range)),
            ReportFigure('Bills', '${data.count}'),
            ReportFigure('This month', rupees(data.thisMonth)),
          ]),
          switch (_view) {
            'plots' => _plots(data),
            'materials' => _materials(data),
            _ => _byCategory(data),
          },
        ],
      ),
    );
  }

  Widget _byCategory(ExpenseSummary data) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [const ReportHeading('By category'), _categories(data)],
  );

  Widget _plots(ExpenseSummary data) {
    final rows = data.byPlot;
    if (rows == null) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Text('Showing one plot. Clear the plot filter to compare every plot and the company.'),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const ReportHeading('Plot by plot'),
        ReportTable(
          headers: const ['Plot', 'Bills', 'Amount'],
          rows: [
            for (final p in rows) [p.name, '${p.count}', rupees(p.amount)],
          ],
          totals: ['Total', '${data.count}', rupees(data.range)],
          firstWidth: 150,
          cellWidth: 110,
          onRowTap: (i) {
            final id = rows[i].plotId;
            if (id != null) context.push('/plots/$id/expenses');
          },
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Text(
            'Plots and the company add up to the total. Tap a plot for its bills.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      ],
    );
  }

  Widget _materials(ExpenseSummary data) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const ReportHeading('By material'),
      ReportTable(
        headers: const ['Material', 'Quantity', 'Amount'],
        rows: [
          for (final m in data.byMaterial) ['${m.name}\n${m.categoryName}', m.quantityText, rupees(m.amount)],
        ],
        firstWidth: 150,
        cellWidth: 110,
        empty: 'No bill lines with a material for these dates.',
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: Text(
          'Only bill lines that name a material. Quantities of different units are never added.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
    ],
  );
}
