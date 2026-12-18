import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/app_card.dart';
import 'dashboard_models.dart';

/// "19 Dec", with the year when it is not this one. [today] is the date the figures were worked out.
String formatDay(String date, String today) {
  if (date == today) return 'Today';
  final format = date.substring(0, 4) == today.substring(0, 4) ? 'd MMM' : 'd MMM yyyy';
  return DateFormat(format).format(DateTime.parse(date));
}

/// An amount that shrinks rather than wraps or is cut off.
class Amount extends StatelessWidget {
  const Amount(this.value, {super.key, this.style});

  final String value;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    alignment: Alignment.centerLeft,
    child: Text(formatMoney(value), style: style ?? Theme.of(context).textTheme.titleLarge),
  );
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.title, {super.key, this.onViewAll});

  final String title;
  final VoidCallback? onViewAll;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 20, bottom: 8),
    child: Row(
      children: [
        Expanded(child: Text(title, style: Theme.of(context).textTheme.titleMedium)),
        if (onViewAll != null)
          TextButton(
            onPressed: onViewAll,
            style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
            child: Text('View all', semanticsLabel: 'View all: $title'),
          ),
      ],
    ),
  );
}

/// The navy card with the period's total.
class HeadlineCard extends StatelessWidget {
  const HeadlineCard({super.key, required this.overview, required this.periodLabel, required this.thisDay});

  final Overview overview;
  final String periodLabel;

  /// The phone's date in India, to name a saved "today" by its date once the day has passed.
  final String thisDay;

  @override
  Widget build(BuildContext context) {
    TextStyle style(double size, Color color, [FontWeight weight = FontWeight.w700]) =>
        AppFonts.style(AppFonts.heading, size, weight, color);
    final asOf = overview.today == thisDay ? null : DateFormat('d MMM').format(DateTime.parse(overview.today));
    Widget part(String label, String amount) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: style(12, AppColors.mutedOnNavy, FontWeight.w500)),
          Amount(amount, style: style(18, AppColors.surface)),
        ],
      ),
    );
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.navySecondary,
        borderRadius: BorderRadius.circular(AppTheme.cardRadius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Total expenses · $periodLabel', style: style(13, AppColors.mutedOnNavy, FontWeight.w500)),
          Amount(overview.expenses['total'] as String, style: style(34, AppColors.goldLight)),
          const SizedBox(height: 12),
          Row(
            children: [
              part(asOf == null ? 'Today' : 'On $asOf', overview.expenses['today'] as String),
              part(asOf == null ? 'This month' : 'Month to $asOf', overview.expenses['thisMonth'] as String),
            ],
          ),
        ],
      ),
    );
  }
}

/// A small figure with what it is above and what it counts below.
class StatCard extends StatelessWidget {
  const StatCard({super.key, required this.label, required this.value, this.caption, this.money = false});

  final String label;
  final String value;
  final String? caption;
  final bool money;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return AppCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: text.bodySmall),
          const SizedBox(height: 4),
          money ? Amount(value) : Text(value, style: text.titleLarge),
          if (caption != null) Text(caption!, style: text.labelSmall),
        ],
      ),
    );
  }
}

/// Cards of equal height side by side. Not IntrinsicHeight: the amounts inside scale to fit.
class StatRow extends StatelessWidget {
  const StatRow(this.cards, {super.key});

  final List<Widget> cards;

  @override
  Widget build(BuildContext context) => Table(
    defaultVerticalAlignment: TableCellVerticalAlignment.intrinsicHeight,
    children: [
      TableRow(
        children: [
          for (final (index, card) in cards.indexed)
            Padding(
              padding: EdgeInsets.only(left: index == 0 ? 0 : 8),
              child: card,
            ),
        ],
      ),
    ],
  );
}

/// A label on the left and its value on the right.
class FigureRow extends StatelessWidget {
  const FigureRow(this.label, this.value, {super.key});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Expanded(child: Text(label)),
        const SizedBox(width: 12),
        Text(value, style: Theme.of(context).textTheme.titleSmall),
      ],
    ),
  );
}

class _EntryRow extends StatelessWidget {
  const _EntryRow({required this.title, required this.detail, this.amount, required this.note, this.alert = false});

  final String title, detail, note;
  final String? amount;
  final bool alert;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: text.titleSmall),
                Text(detail, style: text.bodySmall),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (amount != null) Text(formatMoney(amount!), style: text.titleSmall),
              Text(note, style: text.labelSmall?.copyWith(color: alert ? AppColors.danger : null)),
            ],
          ),
        ],
      ),
    );
  }
}

class TransactionRow extends StatelessWidget {
  const TransactionRow(this.item, {super.key, required this.today});

  final Transaction item;
  final String today;

  @override
  Widget build(BuildContext context) {
    final owing = switch (item.status) {
      'unpaid' => 'Unpaid',
      'part_paid' => 'Part paid',
      _ => null,
    };
    return _EntryRow(
      title: item.title,
      detail: [item.plot, item.party, item.account].nonNulls.join(' · '),
      amount: item.amount,
      note: [formatDay(item.date, today), ?owing].join(' · '),
    );
  }
}

class UpcomingRow extends StatelessWidget {
  const UpcomingRow(this.item, {super.key, required this.today});

  final Upcoming item;
  final String today;

  @override
  Widget build(BuildContext context) => _EntryRow(
    title: item.kind == 'payment' ? 'Payment due · ${item.title}' : item.title,
    detail: item.kind == 'payment'
        ? item.detail
        : '${item.detail} · ${item.status == 'in_progress' ? 'In progress' : 'Planned'}',
    amount: item.amount,
    note: item.overdue ? 'Overdue · ${formatDay(item.date, today)}' : formatDay(item.date, today),
    alert: item.overdue,
  );
}
