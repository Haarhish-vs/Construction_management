import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/app_providers.dart';
import '../../core/errors/api_exception.dart';
import '../../core/network/connection.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/cached_data_view.dart';
import '../customers/pickers.dart';
import '../plots/plot_widgets.dart';
import 'schedule_models.dart';
import 'schedule_providers.dart';
import 'schedule_widgets.dart';

/// One schedule in full, with what can be done to it: done, reschedule, edit or cancel. A supplier payment reminder can
/// be moved, edited or cancelled, but it is settled by the supplier's bills being paid, never from here.
class ScheduleDetailScreen extends ConsumerStatefulWidget {
  const ScheduleDetailScreen({super.key, required this.id});

  final String id;

  @override
  ConsumerState<ScheduleDetailScreen> createState() => _ScheduleDetailScreenState();
}

class _ScheduleDetailScreenState extends ConsumerState<ScheduleDetailScreen> {
  var _busy = false;
  ApiException? _failure;

  Future<void> _run(Future<Object?> Function() work, String message) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _busy = true;
      _failure = null;
    });
    try {
      await work();
      if (!mounted) return;
      await schedulesChanged(ref);
      messenger.showSnackBar(SnackBar(content: Text(message)));
    } on ApiException catch (error) {
      if (mounted) setState(() => _failure = error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reschedule(ScheduleItem item) async {
    final now = DateTime.now();
    final current = DateTime.parse(item.dueDate);
    final today = DateTime(now.year, now.month, now.day);
    final date = await showDatePicker(
      context: context,
      initialDate: current.isBefore(today) ? today : current,
      firstDate: today,
      lastDate: DateTime(2100),
      helpText: 'Move to',
    );
    if (date == null || !mounted) return;
    String? time = item.dueTime;
    if (!item.isSupplier && mounted) {
      final picked = await showTimePicker(
        context: context,
        initialTime: item.dueTime == null
            ? const TimeOfDay(hour: 9, minute: 0)
            : TimeOfDay(
                hour: int.parse(item.dueTime!.substring(0, 2)),
                minute: int.parse(item.dueTime!.substring(3, 5)),
              ),
        helpText: 'Time (cancel to keep ${timeLabel(item.dueTime).toLowerCase()})',
      );
      if (picked != null) {
        time = '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
      }
    }
    final day =
        '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
    await _run(
      () => ref.read(schedulesApiProvider).reschedule(item.id, {'dueDate': day, if (!item.isSupplier) 'dueTime': time}),
      'Moved to ${formatDate(day)}',
    );
  }

  Future<void> _cancel(ScheduleItem item) async {
    final sure = await confirm(
      context,
      title: item.repeats ? 'Cancel all repeats?' : 'Cancel this schedule?',
      body: item.repeats
          ? 'This stops the whole repeating schedule. Dates already done are kept.'
          : 'It moves to the Cancelled list and stops reminding you.',
      action: 'Cancel schedule',
      dismiss: 'Keep it',
    );
    if (!sure || !mounted) return;
    await _run(() => ref.read(schedulesApiProvider).cancel(item.id), 'Schedule cancelled');
  }

  Future<void> _complete(ScheduleItem item) async {
    await _run(
      () => ref.read(schedulesApiProvider).complete(item.id),
      item.repeats ? 'Done. Moved to the next date' : 'Marked as done',
    );
  }

  @override
  Widget build(BuildContext context) {
    final value = ref.watch(scheduleProvider(widget.id));
    final online = ref.watch(isOnlineProvider);
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Schedule')),
      body: CachedDataView<ScheduleItem>(
        value: value,
        online: online,
        onRefresh: () {
          ref.read(connectionProvider.notifier).check();
          ref.invalidate(scheduleProvider(widget.id));
        },
        builder: (context, item) {
          final can = online && !_busy;
          Widget row(String label, String? body) => body == null
              ? const SizedBox.shrink()
              : Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(width: 110, child: Text(label, style: text.labelMedium)),
                      Expanded(child: Text(body)),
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
                    Text(item.title, style: text.titleMedium),
                    const SizedBox(height: 4),
                    Text(stateLabel(item), style: text.labelLarge?.copyWith(color: stateColor(item.state))),
                    row('Kind', item.kindLabel),
                    row('Date', formatDate(item.dueDate)),
                    row('Time', timeLabel(item.dueTime)),
                    row('Priority', item.isSupplier ? null : priorityLabels[item.priority]),
                    row('Plot', item.plotName ?? (item.isSupplier ? null : 'General (no plot)')),
                    row('Supplier', item.supplierName),
                    row('Amount', item.amount == null ? null : formatMoney(item.amount!)),
                    row(
                      'Repeats',
                      item.repeats
                          ? '${repeatLabels[item.recurrence]}${item.recurrenceUntil == null ? '' : ' until ${formatDate(item.recurrenceUntil!)}'}'
                          : null,
                    ),
                    row('Last done', item.lastCompletedOn == null ? null : formatDate(item.lastCompletedOn!)),
                    row(
                      'Reminder',
                      item.isSupplier
                          ? '9:00 AM on the day'
                          : leadChoices[item.remindBeforeMinutes] ?? '${item.remindBeforeMinutes} minutes before',
                    ),
                    row('Note', item.description),
                  ],
                ),
              ),
              if (item.isSupplier) ...[
                const SizedBox(height: 8),
                Text(
                  item.state == 'completed'
                      ? 'Settled automatically: the supplier has no unpaid bills.'
                      : "This only reminds you. It is marked paid automatically when the supplier's bills are paid, and it never makes a payment.",
                  style: text.bodySmall,
                ),
              ],
              if (_failure != null) ...[
                const SizedBox(height: 12),
                Text(_failure!.message, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ],
              const SizedBox(height: 16),
              if (!online) const OfflineNote(),
              if (item.isPending) ...[
                if (!item.isSupplier)
                  AppButton(
                    label: item.repeats ? 'Done for this date' : 'Mark as done',
                    loading: _busy,
                    onPressed: can ? () => _complete(item) : null,
                  ),
                if (!item.isSupplier) const SizedBox(height: 8),
                AppButton.secondary(label: 'Reschedule', onPressed: can ? () => _reschedule(item) : null),
                const SizedBox(height: 8),
                AppButton.secondary(
                  label: 'Edit',
                  onPressed: can ? () => context.push('/schedules/${item.id}/edit') : null,
                ),
                const SizedBox(height: 8),
                AppButton.secondary(label: 'Cancel schedule', onPressed: can ? () => _cancel(item) : null),
                if (item.isSupplier && item.supplierId != null) ...[
                  const SizedBox(height: 8),
                  AppButton.secondary(
                    label: 'Open supplier',
                    onPressed: () => context.push('/parties/suppliers/${item.supplierId}'),
                  ),
                ],
              ] else
                Text(switch (item.status) {
                  'completed' => item.completedAt == null ? 'Done.' : 'Done on ${formatSyncTime(item.completedAt!)}.',
                  _ => item.cancelledAt == null ? 'Cancelled.' : 'Cancelled on ${formatSyncTime(item.cancelledAt!)}.',
                }, style: text.bodyMedium?.copyWith(color: AppColors.muted)),
            ],
          );
        },
      ),
    );
  }
}
