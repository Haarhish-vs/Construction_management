import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_colors.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/app_card.dart';
import '../plots/plot_widgets.dart';
import 'expense_models.dart';

const expenseStatusLabels = {'posted': 'Posted', 'draft': 'Draft', 'reversed': 'Cancelled'};

/// The period a figure covers: all dates, today, this month or two chosen dates.
enum Period { all, today, month, custom }

({String? from, String? to}) rangeOf(Period period, String today, {String? from, String? to}) => switch (period) {
  Period.all => (from: null, to: null),
  Period.today => (from: today, to: today),
  Period.month => (from: '${today.substring(0, 8)}01', to: today),
  Period.custom => (from: from, to: to),
};

/// All time, Today, This month, or a custom range picked from the calendar.
class PeriodBar extends StatelessWidget {
  const PeriodBar({
    super.key,
    required this.period,
    required this.today,
    required this.from,
    required this.to,
    required this.onChanged,
  });

  final Period period;
  final String today;
  final String? from, to;
  final void Function(Period period, String? from, String? to) onChanged;

  Future<void> _custom(BuildContext context) async {
    final now = DateTime.parse(today);
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: now,
      initialDateRange: from != null && to != null
          ? DateTimeRange(start: DateTime.parse(from!), end: DateTime.parse(to!))
          : null,
    );
    if (picked != null) onChanged(Period.custom, isoDate(picked.start), isoDate(picked.end));
  }

  @override
  Widget build(BuildContext context) {
    Widget chip(Period value, String label) => Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Text(label),
        selected: period == value,
        onSelected: (_) => value == Period.custom ? _custom(context) : onChanged(value, null, null),
      ),
    );
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
      child: Row(
        children: [
          chip(Period.all, 'All time'),
          chip(Period.today, 'Today'),
          chip(Period.month, 'This month'),
          chip(
            Period.custom,
            period == Period.custom && from != null && to != null
                ? '${formatDate(from!)} – ${formatDate(to!)}'
                : 'Custom range',
          ),
        ],
      ),
    );
  }
}

/// A line of the expense list. Opens the expense.
class ExpenseTile extends StatelessWidget {
  const ExpenseTile(this.expense, {super.key, this.showAmount = true});

  final ExpenseRow expense;

  /// With a category filter, [ExpenseRow.amount] is that category's part of a bill.
  final bool showAmount;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final partial = expense.amount != expense.total;
    final cancelled = expense.status == 'reversed';
    return AppCard(
      onTap: () => context.push('/expenses/${expense.id}'),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  expense.description.isEmpty ? expense.number : expense.description,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: text.titleMedium?.copyWith(
                    decoration: cancelled ? TextDecoration.lineThrough : null,
                    color: cancelled ? AppColors.muted : null,
                  ),
                ),
                const SizedBox(height: 2),
                Text([formatDate(expense.date), expense.where, ?expense.partyName].join(' · '), style: text.bodySmall),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  children: [
                    if (expense.status != 'posted') StatusPill(expense.status, expenseStatusLabels),
                    StatusPill('terms', {'terms': paymentTermLabels[expense.paymentTerms]!}),
                  ],
                ),
              ],
            ),
          ),
          if (showAmount)
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(formatMoney(expense.amount), style: text.titleMedium),
                if (partial) Text('of ${formatMoney(expense.total)}', style: text.labelSmall),
              ],
            ),
        ],
      ),
    );
  }
}

/// Cumulative, today, this month and the chosen range, side by side.
class TotalsCard extends StatelessWidget {
  const TotalsCard({super.key, required this.summary, required this.rangeLabel});

  final ExpenseSummary summary;

  /// Null when no custom range is chosen.
  final String? rangeLabel;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    Widget cell(String label, String amount) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: text.labelSmall),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(formatMoney(amount), style: text.titleMedium),
          ),
        ],
      ),
    );
    return AppCard(
      child: Column(
        children: [
          Row(
            children: [
              cell('Total so far', summary.all),
              cell('Today', summary.today),
              cell('This month', summary.thisMonth),
            ],
          ),
          if (rangeLabel != null) ...[
            const Divider(height: 24),
            Row(children: [cell(rangeLabel!, summary.range)]),
          ],
        ],
      ),
    );
  }
}

/// Category-wise (every category), material-wise and, for the whole business, plot-wise totals.
class BreakdownSection extends StatelessWidget {
  const BreakdownSection({super.key, required this.summary, this.onPlot});

  final ExpenseSummary summary;
  final void Function(PlotTotal plot)? onPlot;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    Widget row(String label, String amount, {String? note, VoidCallback? onTap, bool dim = false}) => InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: text.bodyMedium?.copyWith(color: dim ? AppColors.muted : null)),
                  if (note != null) Text(note, style: text.labelSmall),
                ],
              ),
            ),
            Text(formatMoney(amount), style: text.titleSmall?.copyWith(color: dim ? AppColors.muted : null)),
          ],
        ),
      ),
    );
    Widget title(String label) => Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 4),
      child: Text(label, style: text.titleMedium),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        title('By category'),
        AppCard(
          child: Column(
            children: [
              for (final category in summary.byCategory)
                row(
                  category.name,
                  category.amount,
                  dim: category.amount == '0.00',
                  note: category.count == 0 ? null : '${category.count} ${category.count == 1 ? 'bill' : 'bills'}',
                ),
            ],
          ),
        ),
        title('By material'),
        AppCard(
          child: summary.byMaterial.isEmpty
              ? const Text('No material bought in this period.')
              : Column(
                  children: [
                    for (final material in summary.byMaterial)
                      row(material.name, material.amount, note: '${material.categoryName} · ${material.quantityText}'),
                  ],
                ),
        ),
        if (summary.byPlot case final plots?) ...[
          title('By plot'),
          AppCard(
            child: plots.isEmpty
                ? const Text('No expenses in this period.')
                : Column(
                    children: [
                      for (final plot in plots)
                        row(
                          plot.name,
                          plot.amount,
                          note: '${plot.count} ${plot.count == 1 ? 'expense' : 'expenses'}',
                          onTap: onPlot == null ? null : () => onPlot!(plot),
                        ),
                    ],
                  ),
          ),
        ],
      ],
    );
  }
}
