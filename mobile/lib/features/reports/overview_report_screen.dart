import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/connection.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/cached_data_view.dart';
import '../dashboard/dashboard_models.dart' as dash;
import '../dashboard/dashboard_providers.dart';
import 'report_models.dart';
import 'report_providers.dart';
import 'report_widgets.dart';

/// The business at a glance for a period: total expenses split into plots and the company, labour, supplier dues,
/// unpaid wages, account balances, and a check that the figures agree with one another.
class OverviewReportScreen extends ConsumerStatefulWidget {
  const OverviewReportScreen({super.key});

  @override
  ConsumerState<OverviewReportScreen> createState() => _OverviewReportScreenState();
}

class _OverviewReportScreenState extends ConsumerState<OverviewReportScreen> {
  var _range = const ReportRange();

  @override
  Widget build(BuildContext context) {
    final online = ref.watch(isOnlineProvider);
    final dates = _range.dates;
    final period = _range.period.name == 'custom'
        ? dash.Period('custom', dates.from, dates.to)
        : dash.Period(_range.period.name);
    final overview = ref.watch(overviewProvider(period));
    final check = ref.watch(reconciliationProvider((from: dates.from, to: dates.to))).value?.data;
    return Scaffold(
      appBar: AppBar(title: const Text('Overview')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ReportFilters(range: _range, onRange: (value) => setState(() => _range = value)),
          Expanded(
            child: CachedDataView<dash.Overview>(
              value: overview,
              online: online,
              onRefresh: () {
                ref.read(connectionProvider.notifier).check();
                ref.invalidate(overviewProvider);
                ref.invalidate(reconciliationProvider);
              },
              builder: (context, data) => ListView(
                padding: const EdgeInsets.only(bottom: 16),
                children: [
                  ReportFigures([
                    ReportFigure('Total expenses', rupees(data.expenses['total'] as String)),
                    ReportFigure('Plots', check == null ? '…' : rupees(check.plots)),
                    ReportFigure('Company', check == null ? '…' : rupees(check.general)),
                  ]),
                  ReportFigures([
                    ReportFigure('Labour', rupees(data.labour['total'] as String)),
                    ReportFigure(
                      'Supplier due',
                      rupees(data.suppliers['outstanding'] as String),
                      note: '${data.suppliers['count']} to pay',
                    ),
                    ReportFigure('Unpaid wages', rupees(data.wages['unpaid'] as String)),
                  ]),
                  ReportFigures([
                    ReportFigure('Balance now', rupees(data.money['balance'] as String)),
                    ReportFigure('Money received', rupees(data.money['received'] as String)),
                    ReportFigure('Money paid out', rupees(data.money['paidOut'] as String)),
                  ]),
                  const ReportHeading('By category'),
                  ReportTable(
                    headers: const ['Category', 'Amount'],
                    rows: [
                      for (final c in data.categories) [c['name'] as String, rupees(c['amount'] as String)],
                    ],
                    totals: ['Total', rupees(data.expenses['total'] as String)],
                    firstWidth: 190,
                    cellWidth: 120,
                  ),
                  const ReportHeading('Do the figures agree?'),
                  if (check != null)
                    _Reconciliation(check)
                  else
                    const Padding(padding: EdgeInsets.all(16), child: Text('Checking…')),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                    child: Text(
                      'Expenses are counted on the expense date, paid or not, without cancelled bills. Balances, supplier dues and unpaid wages are as of now.',
                      style: Theme.of(context).textTheme.bodySmall,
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

class _Reconciliation extends StatelessWidget {
  const _Reconciliation(this.check);

  final Reconciliation check;

  @override
  Widget build(BuildContext context) {
    Widget line(bool ok, String text) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(ok ? Icons.check_circle : Icons.error, size: 18, color: ok ? AppColors.success : AppColors.danger),
          const SizedBox(width: 8),
          Expanded(child: Text(text)),
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            line(
              check.expenseDifference == '0.00',
              'Overall ${rupees(check.overall)} = plots ${rupees(check.plots)} + company ${rupees(check.general)}',
            ),
            line(
              check.labourDifference == '0.00',
              'Labour days ${rupees(check.labourDayTotals)} = wages on their workers ${rupees(check.labourWorkerWages)}',
            ),
            line(
              check.accountsDifference == '0.00',
              'Account balances ${rupees(check.accountsTotal)} = opening balances and every ledger entry ${rupees(check.accountsFromLedger)}',
            ),
            const Divider(),
            Text(
              'Supplier bills ${rupees(check.supplierBilled)} − payments ${rupees(check.supplierPaid)} = owed ${rupees(check.supplierOutstanding)}',
            ),
            const SizedBox(height: 4),
            Text(
              'Posted wages ${rupees(check.wagesPosted)} − paid ${rupees(check.wagesPaid)} = unpaid ${rupees(check.wagesUnpaid)}',
            ),
            const SizedBox(height: 8),
            Text(
              check.reconciled ? 'Everything reconciles.' : 'Something does not agree. Check the lines marked in red.',
              style: Theme.of(
                context,
              ).textTheme.titleSmall?.copyWith(color: check.reconciled ? AppColors.success : AppColors.danger),
            ),
          ],
        ),
      ),
    );
  }
}
