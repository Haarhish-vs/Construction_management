import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/network/connection.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/app_loader.dart';
import '../../core/widgets/cached_data_view.dart';
import '../../core/widgets/error_view.dart';
import '../../data/repositories/cached_repository.dart';
import 'account_button.dart';
import 'dashboard_models.dart';
import 'dashboard_providers.dart';
import 'dashboard_widgets.dart';

/// The date in India, which is what the server calls today.
String indiaToday([DateTime? now]) =>
    DateFormat('yyyy-MM-dd').format((now ?? DateTime.now()).toUtc().add(const Duration(hours: 5, minutes: 30)));

String periodLabel(Period period) {
  String day(String date) => DateFormat('d MMM yyyy').format(DateTime.parse(date));
  return switch (period.key) {
    'today' => 'Today',
    'month' => 'This month',
    'year' => 'This financial year',
    'custom' => period.from == period.to ? day(period.from!) : '${day(period.from!)} to ${day(period.to!)}',
    _ => 'All time',
  };
}

class DashboardScreen extends ConsumerStatefulWidget {
  const DashboardScreen({super.key});

  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends ConsumerState<DashboardScreen> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: () => refreshDashboard(ref));
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  void _refresh() {
    ref.read(connectionProvider.notifier).check();
    refreshDashboard(ref);
  }

  @override
  Widget build(BuildContext context) {
    final period = ref.watch(periodProvider);
    final hour = DateTime.now().hour;
    final greeting = hour < 12 ? 'Good morning' : (hour < 17 ? 'Good afternoon' : 'Good evening');
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 68,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('$greeting, Admin'),
            Text(
              DateFormat('EEEE, d MMMM yyyy').format(DateTime.now()),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: AppColors.mutedOnNavy),
            ),
          ],
        ),
        actions: const [AccountButton()],
      ),
      body: Column(
        children: [
          const _PeriodFilter(),
          Expanded(
            child: CachedDataView<Overview>(
              value: ref.watch(overviewProvider(period)),
              online: ref.watch(isOnlineProvider),
              onRefresh: _refresh,
              builder: (context, overview) => RefreshIndicator(
                onRefresh: () async {
                  _refresh();
                  await ref.read(overviewProvider(period).future).then((_) {}, onError: (_) {});
                },
                child: _Body(overview),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PeriodFilter extends ConsumerWidget {
  const _PeriodFilter();

  Future<void> _pickRange(BuildContext context, WidgetRef ref) async {
    final current = ref.read(periodProvider);
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime.parse(indiaToday()),
      initialDateRange: current.key == 'custom'
          ? DateTimeRange(start: DateTime.parse(current.from!), end: DateTime.parse(current.to!))
          : null,
    );
    if (range == null) return;
    String text(DateTime d) => DateFormat('yyyy-MM-dd').format(d);
    ref.read(periodProvider.notifier).select(Period('custom', text(range.start), text(range.end)));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(periodProvider).key;
    Widget chip(String key, String label, VoidCallback onTap) => Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(label: Text(label), selected: selected == key, onSelected: (_) => onTap()),
    );
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
      child: Row(
        children: [
          for (final (key, label) in const [
            ('all', 'All time'),
            ('today', 'Today'),
            ('month', 'This month'),
            ('year', 'This year'),
          ])
            chip(key, label, () => ref.read(periodProvider.notifier).select(Period(key))),
          chip('custom', 'Custom', () => _pickRange(context, ref)),
        ],
      ),
    );
  }
}

class _Body extends ConsumerWidget {
  const _Body(this.data);

  final Overview data;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final period = ref.watch(periodProvider);
    final label = periodLabel(period);
    final text = Theme.of(context).textTheme;
    final money = data.money;
    final plots = data.plots;
    final projects = data.projects;
    final progress = data.progress;
    final labour = data.labour;
    final percent = progress['averagePercent'] as int?;
    const typeNames = {'cash': 'Cash', 'bank': 'Bank', 'upi': 'UPI', 'other': 'Other'};
    String amount(Object? value) => formatMoney(value! as String);
    String count(Object? n, String one) => '$n $one${n == 1 ? '' : 's'}';
    Widget card(List<Widget> children) => AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
    );

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        HeadlineCard(overview: data, periodLabel: label, thisDay: indiaToday()),
        const SizedBox(height: 8),
        StatRow([
          StatCard(label: 'Active plots', value: '${plots['active']}', caption: 'of ${plots['total']}'),
          StatCard(
            label: 'Supplier due',
            value: data.suppliers['outstanding'] as String,
            money: true,
            caption: count(data.suppliers['count'], 'supplier'),
          ),
          StatCard(label: 'Labour', value: labour['total'] as String, money: true, caption: label),
        ]),
        const SizedBox(height: 8),
        card([
          Text('Cash, bank and UPI balance', style: text.bodySmall),
          Amount(money['balance'] as String, style: text.headlineMedium),
          if (data.balances.isEmpty) const Text('No accounts yet.'),
          for (final b in data.balances) FigureRow(typeNames[b['type']] ?? '${b['type']}', amount(b['amount'])),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(onPressed: () => context.push('/accounts'), child: const Text('Manage accounts')),
          ),
        ]),
        const SectionTitle('Money movement'),
        card([
          Text(label, style: text.bodySmall),
          FigureRow('Money received', amount(money['received'])),
          FigureRow('Money paid out', amount(money['paidOut'])),
          FigureRow('Expenses booked', amount(data.expenses['total'])),
          const SizedBox(height: 4),
          Text('Expenses count when booked, paid or not. Paid out counts when money leaves.', style: text.labelSmall),
        ]),
        const SectionTitle('To pay'),
        StatRow([
          StatCard(
            label: 'Supplier outstanding',
            value: data.suppliers['outstanding'] as String,
            money: true,
            caption: '${count(data.suppliers['count'], 'supplier')} to pay',
          ),
          StatCard(
            label: 'Unpaid wages',
            value: data.wages['unpaid'] as String,
            money: true,
            caption: '${count(data.wages['workers'], 'worker')} to pay',
          ),
        ]),
        const SectionTitle('Expenses by category'),
        card([
          if (data.categories.isEmpty) const Text('No expenses in this period.'),
          for (final category in data.categories) FigureRow(category['name'] as String, amount(category['amount'])),
        ]),
        const SectionTitle('Plots and projects'),
        card([
          FigureRow('Total plots', '${plots['total']}'),
          Text(
            '${plots['active']} active · ${plots['onHold']} on hold · ${plots['completed']} completed · '
            '${plots['cancelled']} cancelled',
            style: text.bodySmall,
          ),
          const Divider(height: 20),
          FigureRow('Projects', '${projects['total']}'),
          Text(
            '${projects['inProgress']} in progress · ${projects['notStarted']} not started · '
            '${projects['onHold']} on hold · ${projects['completed']} completed · ${projects['cancelled']} cancelled',
            style: text.bodySmall,
          ),
          const Divider(height: 20),
          if (percent == null)
            const Text('No construction stages yet.')
          else ...[
            FigureRow('Construction progress', '$percent%'),
            LinearProgressIndicator(value: percent / 100, minHeight: 8, borderRadius: BorderRadius.circular(4)),
            const SizedBox(height: 4),
            Text(
              'Average of ${count(progress['stages'], 'stage')}: ${progress['completed']} completed, '
              '${progress['inProgress']} in progress, ${progress['pending']} pending, ${progress['onHold']} on hold',
              style: text.bodySmall,
            ),
          ],
        ]),
        SectionTitle('Labour', onViewAll: () => context.push('/parties/labour')),
        card([
          Text(label, style: text.bodySmall),
          FigureRow('Attendance wages', amount(labour['wages'])),
          FigureRow('Contractor labour bills', amount(labour['contractorBills'])),
          FigureRow('Days worked', '${labour['daysWorked']}'.replaceAll('.0', '')),
          FigureRow('Active workers', '${labour['activeWorkers']}'),
          FigureRow(data.today == indiaToday() ? 'Present today' : 'Present that day', '${labour['presentToday']}'),
        ]),
        SectionTitle('Upcoming', onViewAll: () => context.go('/home/upcoming')),
        _Preview(
          value: ref.watch(upcomingProvider(1)),
          empty: 'No payment reminders or planned work.',
          row: (item) => UpcomingRow(item, today: data.today),
          onRetry: () => ref.invalidate(upcomingProvider),
        ),
        SectionTitle('Recent transactions', onViewAll: () => context.go('/home/transactions')),
        _Preview(
          value: ref.watch(transactionsProvider((period, 1))),
          empty: 'No transactions in this period.',
          row: (item) => TransactionRow(item, today: data.today),
          onRetry: () => ref.invalidate(transactionsProvider),
        ),
      ],
    );
  }
}

/// The first few rows of a list.
class _Preview<T> extends StatelessWidget {
  const _Preview({required this.value, required this.empty, required this.row, required this.onRetry});

  static const shown = 5;

  final AsyncValue<CacheSnapshot<DashboardPage<T>>> value;
  final String empty;
  final Widget Function(T item) row;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    if (value.hasError && !value.isLoading) {
      return AppCard(
        child: ErrorView(error: value.error!, onRetry: onRetry),
      );
    }
    final snapshot = value.value;
    if (snapshot == null) return const AppCard(child: AppLoader());
    final items = snapshot.data.items;
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: items.isEmpty
            ? [Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(empty))]
            : [for (final item in items.take(shown)) row(item)],
      ),
    );
  }
}
