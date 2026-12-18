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
import '../plots/plot_widgets.dart';
import '../suppliers/supplier_models.dart' show methodLabels;
import 'labour_models.dart';
import 'labour_providers.dart';

/// One worker: wages, paid and owed, and the attendance and payments behind them.
class WorkerDetailScreen extends ConsumerStatefulWidget {
  const WorkerDetailScreen({super.key, required this.id});

  final String id;

  @override
  ConsumerState<WorkerDetailScreen> createState() => _WorkerDetailScreenState();
}

class _WorkerDetailScreenState extends ConsumerState<WorkerDetailScreen> {
  var _tab = 'attendance';
  var _state = 'all';
  var _pages = 1;

  @override
  Widget build(BuildContext context) {
    final value = ref.watch(workerProvider(widget.id));
    final online = ref.watch(isOnlineProvider);
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: Text(value.value?.data.name ?? 'Worker')),
      body: CachedDataView<Worker>(
        value: value,
        online: online,
        onRefresh: () {
          ref.read(connectionProvider.notifier).check();
          ref.invalidate(workerProvider(widget.id));
        },
        builder: (context, worker) {
          Widget info(String label, String? v) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 2, child: Text(label, style: text.bodySmall)),
                Expanded(
                  flex: 3,
                  child: Text(v ?? 'Not set', textAlign: TextAlign.end, style: text.titleSmall),
                ),
              ],
            ),
          );
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            children: [
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(child: Text(worker.name, style: text.titleMedium)),
                        StatusPill(worker.isActive ? 'active' : 'inactive', const {
                          'active': 'Active',
                          'inactive': 'Inactive',
                        }),
                      ],
                    ),
                    const SizedBox(height: 8),
                    info('Code', worker.code),
                    info('Plot', worker.plotName),
                    info('Skill', worker.skill),
                    info('Daily wage', worker.hasNoRate ? 'Typed each day' : formatMoney(worker.dailyWage)),
                    info('Phone', worker.phone),
                    info('Joined', worker.joiningDate == null ? null : formatDate(worker.joiningDate!)),
                    if (worker.address != null) info('Address', worker.address),
                    if (worker.notes != null) info('Notes', worker.notes),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('Wages owed to this worker', style: text.bodySmall),
                    Text(formatMoney(worker.unpaid), style: text.headlineSmall),
                    const SizedBox(height: 8),
                    info('Wages posted', formatMoney(worker.wages)),
                    info('Paid', formatMoney(worker.paid)),
                    info('Time worked', daysText(worker.days)),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              if (!online) const OfflineNote(),
              AppButton(
                label: 'Pay wages',
                onPressed: online && worker.isOwed
                    ? () => context.push('/parties/labour/workers/${worker.id}/pay')
                    : null,
              ),
              if (!worker.isOwed)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text('No wages are owed, so there is nothing to pay.', style: text.bodySmall),
                ),
              const SizedBox(height: 8),
              AppButton.secondary(
                label: 'Edit worker',
                onPressed: online ? () => context.push('/parties/labour/workers/${worker.id}/edit') : null,
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                children: [
                  ChoiceChip(
                    label: const Text('Attendance'),
                    selected: _tab == 'attendance',
                    onSelected: (_) => setState(() => _tab = 'attendance'),
                  ),
                  ChoiceChip(
                    label: const Text('Wage payments'),
                    selected: _tab == 'payments',
                    onSelected: (_) => setState(() => _tab = 'payments'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (_tab == 'attendance') ...[
                Wrap(
                  spacing: 8,
                  children: [
                    for (final MapEntry(:key, :value) in const {'all': 'All', 'unpaid': 'Unpaid'}.entries)
                      ChoiceChip(
                        label: Text(value),
                        selected: _state == key,
                        onSelected: (_) => setState(() {
                          _state = key;
                          _pages = 1;
                        }),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                _Attendance(workerId: worker.id, state: _state, pages: _pages, onMore: () => setState(() => _pages++)),
              ] else
                _Payments(workerId: worker.id),
            ],
          );
        },
      ),
    );
  }
}

class _Attendance extends ConsumerWidget {
  const _Attendance({required this.workerId, required this.state, required this.pages, required this.onMore});

  final String workerId, state;
  final int pages;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final values = [for (var page = 1; page <= pages; page++) ref.watch(attendanceProvider((workerId, state, page)))];
    final last = values.last;
    final items = [for (final v in values) ...?v.value?.data.items];
    final first = values.first.value?.data;
    final total = first?.total ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (first != null)
          AppCard(
            child: Text(
              'Present ${first.totals.full} · Half ${first.totals.half} · Absent ${first.totals.absent} · '
              '${daysText(first.totals.days)} · Unpaid ${formatMoney(first.totals.unpaid)}',
              style: text.bodySmall,
            ),
          ),
        const SizedBox(height: 8),
        if (last.value != null && items.isEmpty) const Text('No attendance yet.'),
        for (final row in items) ...[
          AppCard(
            onTap: () => context.push('/parties/labour/days/${row.expenseId}'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${formatDate(row.date)} · ${attendanceLabels[row.status] ?? row.status}',
                        style: text.titleSmall,
                      ),
                    ),
                    Text(formatMoney(row.wage), style: text.titleSmall),
                  ],
                ),
                Text(
                  [
                    row.plotName,
                    if (row.dayStatus != 'posted') dayStatusLabels[row.dayStatus] ?? row.dayStatus,
                    if (row.dayStatus == 'posted') row.unpaid == '0.00' ? 'Paid' : 'Unpaid ${formatMoney(row.unpaid)}',
                  ].join(' · '),
                  style: text.bodySmall,
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],
        if (last.hasError && !last.isLoading)
          ErrorView(error: last.error!, onRetry: () => ref.invalidate(attendanceProvider))
        else if (last.value == null)
          const AppLoader()
        else if (items.length < total)
          AppButton.secondary(label: 'Load more', onPressed: onMore),
      ],
    );
  }
}

class _Payments extends ConsumerWidget {
  const _Payments({required this.workerId});

  final String workerId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final query = (status: 'all', workerId: workerId, plotId: null, from: null, to: null);
    final value = ref.watch(wagePaymentsProvider((query, 1)));
    final items = value.value?.data.items;
    if (items == null) {
      return value.hasError
          ? ErrorView(error: value.error!, onRetry: () => ref.invalidate(wagePaymentsProvider))
          : const AppLoader();
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (items.isEmpty) const Text('No wage payments yet.'),
        for (final p in items) ...[
          AppCard(
            onTap: () => context.push('/parties/labour/payments/${p.id}'),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${formatDate(p.date)} · ${p.number}', style: text.titleSmall),
                      Text('${p.accountName} · ${methodLabels[p.method] ?? p.method}', style: text.bodySmall),
                    ],
                  ),
                ),
                Text(formatMoney(p.amount), style: text.titleSmall),
                if (p.status != 'posted') ...[const SizedBox(width: 8), StatusPill(p.status, wagePaymentStatusLabels)],
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],
      ],
    );
  }
}
