import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/money.dart';
import '../../core/widgets/app_card.dart';
import '../customers/pickers.dart';
import '../expenses/expense_models.dart' hide Supplier;
import '../expenses/expense_pickers.dart';
import 'labour_models.dart';

/// A plot to mark attendance on or to filter by. Labour always belongs to a plot, so the company choice is left out.
Future<PlotChoice?> pickLabourPlot(BuildContext context, WidgetRef ref, {required bool includeAll}) =>
    pickFrom<PlotChoice>(
      context,
      title: includeAll ? 'Filter by plot' : 'Choose the plot',
      find: (search) async => [
        for (final choice in await findPlotChoices(ref, search, includeAll: includeAll))
          if (choice.id != generalPlot) choice,
      ],
      name: (choice) => choice.name,
      detail: (choice) => choice.detail,
    );

/// The account wages are paid from.
Future<Account?> pickAccount(BuildContext context, List<Account> accounts) {
  return pickFrom<Account>(
    context,
    title: 'Pay from which account?',
    find: (search) async => [
      for (final account in accounts)
        if (account.name.toLowerCase().contains(search.toLowerCase())) account,
    ],
    name: (account) => account.name,
    detail: (account) => 'Balance ${formatMoney(account.balance)}',
  );
}

/// Wages, paid and still owed, with the attendance behind them.
class WageTotalsCard extends StatelessWidget {
  const WageTotalsCard({super.key, required this.title, required this.totals});

  final String title;
  final Totals totals;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    Widget figure(String label, String amount, {bool strong = false}) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: text.bodySmall),
          Text(formatMoney(amount), style: strong ? text.titleMedium : text.titleSmall),
        ],
      ),
    );
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: text.titleSmall),
          const SizedBox(height: 8),
          Row(
            children: [
              figure('Wages', totals.wages, strong: true),
              figure('Paid', totals.paid),
              figure('Unpaid', totals.unpaid, strong: totals.unpaid != '0.00'),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Present ${totals.full} · Half ${totals.half} · Absent ${totals.absent} · ${daysText(totals.days)}',
            style: text.bodySmall,
          ),
        ],
      ),
    );
  }
}
