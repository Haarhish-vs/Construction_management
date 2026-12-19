import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/widgets/app_card.dart';

/// The Reports tab: one card for each report. Every report is read only and works from the saved copy offline.
class ReportsScreen extends StatelessWidget {
  const ReportsScreen({super.key});

  static const _reports = [
    (
      Icons.dashboard_outlined,
      'Overview',
      'Total expenses, labour, dues, balances and whether the figures agree',
      '/reports/overview',
    ),
    (
      Icons.apartment_outlined,
      'Plot-wise expenses',
      'Each plot and the company, with totals and bills',
      '/reports/expenses?view=plots',
    ),
    (
      Icons.calendar_month_outlined,
      'Daily and monthly',
      'Expenses by day or month, or for any dates',
      '/reports/expenses?view=dates',
    ),
    (
      Icons.category_outlined,
      'Category-wise',
      'What was spent on each of the categories',
      '/reports/expenses?view=categories',
    ),
    (
      Icons.inventory_2_outlined,
      'Material-wise',
      'Quantity and amount for each material',
      '/reports/expenses?view=materials',
    ),
    (Icons.business_outlined, 'Company expenses', 'Expenses that belong to no plot', '/reports/expenses?view=company'),
    (Icons.engineering_outlined, 'Labour and attendance', 'Days worked, wages paid and unpaid', '/reports/labour'),
    (Icons.local_shipping_outlined, 'Suppliers', 'Bills, payments and what is still owed', '/reports/suppliers'),
    (
      Icons.account_balance_wallet_outlined,
      'Accounts',
      'Opening, money in and out, closing and every entry',
      '/reports/accounts',
    ),
    (Icons.timeline_outlined, 'Progress', 'Project and plot progress, budget and spending', '/reports/progress'),
    (Icons.event_note_outlined, 'Schedules and reminders', 'Upcoming, overdue and completed', '/reports/schedules'),
  ];

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Reports')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          for (final (icon, title, subtitle, path) in _reports) ...[
            AppCard(
              onTap: () => context.push(path),
              child: Row(
                children: [
                  Icon(icon, size: 28),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: text.titleSmall),
                        Text(subtitle, style: text.bodySmall),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right),
                ],
              ),
            ),
            const SizedBox(height: 8),
          ],
        ],
      ),
    );
  }
}
