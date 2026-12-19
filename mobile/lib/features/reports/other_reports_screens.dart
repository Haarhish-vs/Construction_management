import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/network/connection.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/app_loader.dart';
import '../../core/widgets/cached_data_view.dart';
import '../../core/widgets/error_view.dart';
import '../dashboard/dashboard_models.dart' as dash;
import '../expenses/expense_widgets.dart' show Period;
import '../dashboard/dashboard_providers.dart';
import '../labour/labour_models.dart';
import '../labour/labour_providers.dart';
import '../plots/plot_models.dart';
import '../plots/plot_providers.dart';
import '../plots/plot_widgets.dart';
import '../schedules/schedule_models.dart';
import '../schedules/schedule_providers.dart';
import '../suppliers/supplier_models.dart';
import '../suppliers/supplier_providers.dart';
import 'report_models.dart';
import 'report_providers.dart';
import 'report_widgets.dart';

String _days(num days) => days == days.roundToDouble() ? '${days.round()}' : days.toStringAsFixed(1);

/// Attendance and wages: for all plots (a row per plot) or one plot (a row per worker), and day by day or month by month.
/// Wages are the labour expenses, counted once: they are not added to any other expense figure.
class LabourReportScreen extends ConsumerStatefulWidget {
  const LabourReportScreen({super.key});

  @override
  ConsumerState<LabourReportScreen> createState() => _LabourReportScreenState();
}

class _LabourReportScreenState extends ConsumerState<LabourReportScreen> {
  var _range = const ReportRange();
  String? _plotId, _plotName;
  var _by = 'day';
  var _pages = 1;

  @override
  Widget build(BuildContext context) {
    final online = ref.watch(isOnlineProvider);
    final dates = _range.dates;
    final plot = _plotId == 'general' ? null : _plotId;
    final summary = ref.watch(labourSummaryProvider((plotId: plot, from: dates.from, to: dates.to)));
    final pages = [
      for (var p = 1; p <= _pages; p++)
        ref.watch(wagesProvider(((by: _by, plotId: plot, from: dates.from, to: dates.to), p))),
    ];
    final wages = [for (final v in pages) ...?v.value?.data.items];
    final wageTotal = pages.first.value?.data.total ?? 0;
    return Scaffold(
      appBar: AppBar(title: const Text('Labour and attendance')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ReportFilters(
            range: _range,
            onRange: (value) => setState(() {
              _range = value;
              _pages = 1;
            }),
            showPlot: true,
            plotId: _plotId,
            plotName: _plotName,
            onPlot: (id, name) => setState(() {
              _plotId = id;
              _plotName = name;
              _pages = 1;
            }),
          ),
          Expanded(
            child: CachedDataView<LabourSummary>(
              value: summary,
              online: online,
              onRefresh: () {
                ref.read(connectionProvider.notifier).check();
                ref.invalidate(labourSummaryProvider);
                ref.invalidate(wagesProvider);
              },
              builder: (context, data) {
                final r = data.range;
                return ListView(
                  padding: const EdgeInsets.only(bottom: 16),
                  children: [
                    ReportFigures([
                      ReportFigure('Wages', rupees(r.wages)),
                      ReportFigure('Paid', rupees(r.paid)),
                      ReportFigure('Unpaid', rupees(r.unpaid), color: r.unpaid == '0.00' ? null : AppColors.danger),
                    ]),
                    ReportFigures([
                      ReportFigure('Days worked', _days(r.days)),
                      ReportFigure('Present', '${r.present}', note: '${r.full} full, ${r.half} half'),
                      ReportFigure('Absent', '${r.absent}'),
                    ]),
                    if (_plotId == null || _plotId == 'general') ...[
                      const ReportHeading('Plot by plot'),
                      ReportTable(
                        headers: const ['Plot', 'Days', 'Wages', 'Paid', 'Unpaid'],
                        rows: [
                          for (final p in data.byPlot)
                            [
                              p.plotName,
                              _days(p.totals.days),
                              rupees(p.totals.wages),
                              rupees(p.totals.paid),
                              rupees(p.totals.unpaid),
                            ],
                        ],
                        totals: ['Total', _days(r.days), rupees(r.wages), rupees(r.paid), rupees(r.unpaid)],
                        onRowTap: (i) => context.push('/plots/${data.byPlot[i].plotId}/labour'),
                        empty: 'No attendance for these dates.',
                      ),
                    ] else ...[
                      const ReportHeading('Worker by worker'),
                      ReportTable(
                        headers: const ['Worker', 'Days', 'Wages', 'Paid', 'Unpaid'],
                        rows: [
                          for (final w in data.byWorker)
                            [
                              w.name,
                              _days(w.totals.days),
                              rupees(w.totals.wages),
                              rupees(w.totals.paid),
                              rupees(w.totals.unpaid),
                            ],
                        ],
                        totals: ['Total', _days(r.days), rupees(r.wages), rupees(r.paid), rupees(r.unpaid)],
                        empty: 'No attendance for these dates.',
                      ),
                    ],
                    ReportHeading(_by == 'day' ? 'Wages day by day' : 'Wages month by month'),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                      child: Row(
                        children: [
                          for (final (key, label) in [('day', 'Daily'), ('month', 'Monthly')])
                            Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: ChoiceChip(
                                label: Text(label),
                                selected: _by == key,
                                onSelected: (_) => setState(() {
                                  _by = key;
                                  _pages = 1;
                                }),
                              ),
                            ),
                        ],
                      ),
                    ),
                    ReportTable(
                      headers: [_by == 'day' ? 'Day' : 'Month', 'Days', 'Wages', 'Paid', 'Unpaid'],
                      rows: [
                        for (final w in wages)
                          [
                            periodName(w.period),
                            _days(w.totals.days),
                            rupees(w.totals.wages),
                            rupees(w.totals.paid),
                            rupees(w.totals.unpaid),
                          ],
                      ],
                      empty: 'No wages for these dates.',
                    ),
                    if (wages.length < wageTotal)
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: AppButton.secondary(label: 'Load more', onPressed: () => setState(() => _pages++)),
                      ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// What each supplier was billed, what has been paid against those bills, and what is still owed (bills less payments).
class SupplierReportScreen extends ConsumerStatefulWidget {
  const SupplierReportScreen({super.key});

  @override
  ConsumerState<SupplierReportScreen> createState() => _SupplierReportScreenState();
}

class _SupplierReportScreenState extends ConsumerState<SupplierReportScreen> {
  var _owingOnly = false;
  var _pages = 1;

  @override
  Widget build(BuildContext context) {
    final online = ref.watch(isOnlineProvider);
    final query = (search: '', status: 'all', owing: _owingOnly);
    final values = [for (var p = 1; p <= _pages; p++) ref.watch(suppliersProvider((query, p)))];
    final items = [for (final v in values) ...?v.value?.data.items];
    final list = values.first.value?.data;
    return Scaffold(
      appBar: AppBar(title: const Text('Supplier report')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Wrap(
              spacing: 8,
              children: [
                ChoiceChip(
                  label: const Text('All suppliers'),
                  selected: !_owingOnly,
                  onSelected: (_) => setState(() => _owingOnly = false),
                ),
                ChoiceChip(
                  label: const Text('Owed money'),
                  selected: _owingOnly,
                  onSelected: (_) => setState(() => _owingOnly = true),
                ),
              ],
            ),
          ),
          Expanded(
            child: CachedDataView<SupplierList>(
              value: values.first,
              online: online,
              onRefresh: () {
                ref.read(connectionProvider.notifier).check();
                ref.invalidate(suppliersProvider);
              },
              builder: (context, data) => ListView(
                padding: const EdgeInsets.only(bottom: 16),
                children: [
                  ReportFigures([
                    ReportFigure('Total owed', rupees(data.due), color: data.due == '0.00' ? null : AppColors.danger),
                    ReportFigure('Suppliers to pay', '${data.owing}'),
                  ]),
                  const ReportHeading('Supplier by supplier'),
                  ReportTable(
                    headers: const ['Supplier', 'Billed', 'Paid', 'Owed'],
                    rows: [
                      for (final s in items) [s.name, rupees(s.billed), rupees(s.paid), rupees(s.outstanding)],
                    ],
                    onRowTap: (i) => context.push('/parties/suppliers/${items[i].id}'),
                    empty: _owingOnly ? 'No supplier is owed money.' : 'No suppliers yet.',
                  ),
                  if (values.last.hasError && !values.last.isLoading)
                    ErrorView(error: values.last.error!, onRetry: () => ref.invalidate(suppliersProvider))
                  else if (values.last.value == null)
                    const AppLoader()
                  else if (list != null && items.length < list.total)
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: AppButton.secondary(label: 'Load more', onPressed: () => setState(() => _pages++)),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                    child: Text(
                      'Owed = posted bills less the payments allocated to them. Wages and cancelled bills are not included.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                    child: AppButton.secondary(
                      label: 'Payment history',
                      onPressed: () => context.push('/parties/payments'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Every account for a period: where it started, money in and out, adjustments, and where it ended. Transfers between
/// accounts are shown on each account, but are not money in or out of the business.
class AccountsReportScreen extends ConsumerStatefulWidget {
  const AccountsReportScreen({super.key});

  @override
  ConsumerState<AccountsReportScreen> createState() => _AccountsReportScreenState();
}

class _AccountsReportScreenState extends ConsumerState<AccountsReportScreen> {
  // This month, up to today, as in the financial rules.
  var _range = const ReportRange(period: Period.month);

  @override
  Widget build(BuildContext context) {
    final online = ref.watch(isOnlineProvider);
    final dates = _range.dates;
    final value = ref.watch(accountsReportProvider((from: dates.from, to: dates.to)));
    return Scaffold(
      appBar: AppBar(title: const Text('Account report')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ReportFilters(range: _range, onRange: (value) => setState(() => _range = value)),
          Expanded(
            child: CachedDataView<AccountsReport>(
              value: value,
              online: online,
              onRefresh: () {
                ref.read(connectionProvider.notifier).check();
                ref.invalidate(accountsReportProvider);
              },
              builder: (context, data) {
                final t = data.totals;
                return ListView(
                  padding: const EdgeInsets.only(bottom: 16),
                  children: [
                    ReportFigures([
                      ReportFigure('Opening', rupees(t['opening']!)),
                      ReportFigure('Money in', rupees(t['moneyIn']!)),
                      ReportFigure('Money out', rupees(t['moneyOut']!)),
                    ]),
                    ReportFigures([
                      if (t['adjustments'] != '0.00') ReportFigure('Adjustments', rupees(t['adjustments']!)),
                      ReportFigure('Closing', rupees(t['closing']!)),
                      ReportFigure('Balance now', rupees(t['balance']!)),
                    ]),
                    const ReportHeading('Account by account'),
                    ReportTable(
                      headers: const ['Account', 'Opening', 'In', 'Out', 'Closing'],
                      rows: [
                        for (final a in data.items)
                          [a.name, rupees(a.opening), rupees(a.moneyIn), rupees(a.moneyOut), rupees(a.closing)],
                      ],
                      totals: [
                        'Total',
                        rupees(t['opening']!),
                        rupees(t['moneyIn']!),
                        rupees(t['moneyOut']!),
                        rupees(t['closing']!),
                      ],
                      onRowTap: (i) {
                        final d = _range.dates;
                        context.push(
                          '/reports/accounts/${data.items[i].id}?${[if (d.from != null) 'from=${d.from}', if (d.to != null) 'to=${d.to}'].join('&')}',
                        );
                      },
                      empty: 'No accounts yet.',
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                      child: Text(
                        'Tap an account for its entries. In and out on each account include transfers; the Total row does not, because a transfer only moves money between accounts.',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// One account's entries for a period, with the balance after each.
class AccountStatementScreen extends ConsumerStatefulWidget {
  const AccountStatementScreen({super.key, required this.id, this.from, this.to});

  final String id;
  final String? from, to;

  @override
  ConsumerState<AccountStatementScreen> createState() => _AccountStatementScreenState();
}

class _AccountStatementScreenState extends ConsumerState<AccountStatementScreen> {
  var _pages = 1;

  @override
  Widget build(BuildContext context) {
    final online = ref.watch(isOnlineProvider);
    final values = [
      for (var p = 1; p <= _pages; p++)
        ref.watch(statementProvider((id: widget.id, from: widget.from, to: widget.to, page: p))),
    ];
    final first = values.first.value?.data;
    final items = [for (final v in values) ...?v.value?.data.items];
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: Text(first?.name ?? 'Account entries')),
      body: CachedDataView<Statement>(
        value: values.first,
        online: online,
        onRefresh: () {
          ref.read(connectionProvider.notifier).check();
          ref.invalidate(statementProvider);
        },
        builder: (context, data) => ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          children: [
            Text('${formatDate(data.from)} to ${formatDate(data.to)}', style: text.labelLarge),
            const SizedBox(height: 8),
            if (items.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Text('No entries for these dates.', textAlign: TextAlign.center),
              ),
            for (final e in items) ...[
              AppCard(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(e.label, style: text.titleSmall),
                          Text('${formatDate(e.date)} · ${e.number}', style: text.bodySmall),
                          if ((e.description ?? e.source) != null)
                            Text((e.description ?? e.source)!, style: text.bodySmall),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          '${e.isMoneyIn ? '+' : '−'}${rupees(e.amount)}',
                          style: text.titleSmall?.copyWith(color: e.isMoneyIn ? AppColors.success : AppColors.danger),
                        ),
                        Text('Balance ${rupees(e.balance)}', style: text.labelSmall),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
            ],
            if (items.length < data.total)
              AppButton.secondary(label: 'Load more', onPressed: () => setState(() => _pages++)),
          ],
        ),
      ),
    );
  }
}

String _label(String? status) {
  if (status == null) return 'No project';
  final text = status.replaceAll('_', ' ');
  return text[0].toUpperCase() + text.substring(1);
}

/// Where every plot stands: its project, progress, budget and what has been spent.
class ProgressReportScreen extends ConsumerStatefulWidget {
  const ProgressReportScreen({super.key});

  @override
  ConsumerState<ProgressReportScreen> createState() => _ProgressReportScreenState();
}

class _ProgressReportScreenState extends ConsumerState<ProgressReportScreen> {
  var _pages = 1;

  @override
  Widget build(BuildContext context) {
    final online = ref.watch(isOnlineProvider);
    const query = (search: '', status: null, project: null);
    final values = [for (var p = 1; p <= _pages; p++) ref.watch(plotsProvider((query, p)))];
    final items = [for (final v in values) ...?v.value?.data.items];
    final list = values.first.value?.data;
    final home = ref.watch(overviewProvider(dash.Period.all)).value?.data;
    return Scaffold(
      appBar: AppBar(title: const Text('Progress report')),
      body: CachedDataView<PlotList>(
        value: values.first,
        online: online,
        onRefresh: () {
          ref.read(connectionProvider.notifier).check();
          ref.invalidate(plotsProvider);
          ref.invalidate(overviewProvider);
        },
        builder: (context, data) => ListView(
          padding: const EdgeInsets.only(bottom: 16),
          children: [
            ReportFigures([
              ReportFigure('Plots', '${data.total}', note: '${data.active} active'),
              ReportFigure(
                'Average progress',
                home == null
                    ? '…'
                    : (home.progress['averagePercent'] == null ? '—' : '${home.progress['averagePercent']}%'),
              ),
              ReportFigure(
                'Projects',
                home == null ? '…' : '${home.projects['total'] ?? 0}',
                note: home == null ? null : '${home.projects['inProgress'] ?? 0} in progress',
              ),
            ]),
            const ReportHeading('Plot by plot'),
            ReportTable(
              headers: const ['Plot', 'Project', 'Progress', 'Budget', 'Spent'],
              rows: [
                for (final p in items)
                  [
                    p.name,
                    _label(p.projectStatus),
                    p.progressPercent == null ? '—' : '${p.progressPercent}%',
                    rupees(p.constructionBudget),
                    rupees(p.spent),
                  ],
              ],
              onRowTap: (i) => context.push('/plots/${items[i].id}'),
              firstWidth: 130,
              empty: 'No plots yet.',
            ),
            if (list != null && items.length < list.total)
              Padding(
                padding: const EdgeInsets.all(16),
                child: AppButton.secondary(label: 'Load more', onPressed: () => setState(() => _pages++)),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Text(
                'Progress is the average of a plot\'s construction stages that are not cancelled. Budget and spent are the plot\'s own figures. Tap a plot for its stages.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Upcoming, overdue and completed schedules and reminders, with a way into each list.
class SchedulesReportScreen extends ConsumerWidget {
  const SchedulesReportScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final online = ref.watch(isOnlineProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Schedules report')),
      body: CachedDataView<ScheduleSummary>(
        value: ref.watch(scheduleSummaryProvider),
        online: online,
        onRefresh: () {
          ref.read(connectionProvider.notifier).check();
          ref.invalidate(scheduleSummaryProvider);
        },
        builder: (context, s) {
          Widget tile(String label, int count, String view, {Color? color}) => AppCard(
            onTap: () => context.push('/schedules?view=$view'),
            child: Row(
              children: [
                Expanded(child: Text(label, style: Theme.of(context).textTheme.titleSmall)),
                Text('$count', style: Theme.of(context).textTheme.titleMedium?.copyWith(color: color)),
                const Icon(Icons.chevron_right),
              ],
            ),
          );
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              tile('Overdue', s.overdue, 'overdue', color: s.overdue > 0 ? AppColors.danger : null),
              const SizedBox(height: 8),
              AppCard(
                child: Row(
                  children: [
                    Expanded(child: Text('Due today', style: Theme.of(context).textTheme.titleSmall)),
                    Text('${s.dueToday}', style: Theme.of(context).textTheme.titleMedium),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              AppCard(
                child: Row(
                  children: [
                    Expanded(child: Text('Due in the next 7 days', style: Theme.of(context).textTheme.titleSmall)),
                    Text('${s.thisWeek}', style: Theme.of(context).textTheme.titleMedium),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              tile('Upcoming (all)', s.upcoming, 'upcoming'),
              const SizedBox(height: 8),
              tile('Completed', s.completed, 'completed', color: AppColors.success),
              const SizedBox(height: 8),
              AppCard(
                child: Row(
                  children: [
                    Expanded(
                      child: Text('High priority and still open', style: Theme.of(context).textTheme.titleSmall),
                    ),
                    Text('${s.highPriority}', style: Theme.of(context).textTheme.titleMedium),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Supplier payment reminders are included. They only remind: they never pay.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          );
        },
      ),
    );
  }
}
