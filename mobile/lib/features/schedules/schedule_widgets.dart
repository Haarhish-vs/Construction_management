import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/notifications/reminder_notifier.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_card.dart';
import '../customers/pickers.dart';
import '../expenses/expense_pickers.dart';
import '../suppliers/supplier_models.dart';
import '../../app/app_providers.dart';
import 'reminder_providers.dart';
import 'schedule_models.dart';

/// "Today", "Tomorrow" or the day, for the header over a group of schedules.
String dayHeading(String date, {DateTime? today}) {
  final now = today ?? nowInIndia();
  // Both as UTC midnights, so the phone's own time zone cannot shift a day.
  final day = DateTime.parse('${date}T00:00:00Z');
  final start = DateTime.utc(now.year, now.month, now.day);
  final gap = day.difference(start).inDays;
  final text = DateFormat('EEE, d MMM yyyy').format(day);
  return switch (gap) {
    0 => 'Today · $text',
    1 => 'Tomorrow · $text',
    -1 => 'Yesterday · $text',
    _ => text,
  };
}

Color stateColor(String state) => switch (state) {
  'overdue' => AppColors.danger,
  'today' => AppColors.goldDeep,
  'completed' => AppColors.success,
  _ => AppColors.muted,
};

String stateLabel(ScheduleItem item) => switch (item.state) {
  'overdue' => 'Overdue',
  'today' => 'Today',
  'completed' => item.isSupplier ? 'Settled' : 'Done',
  'cancelled' => 'Cancelled',
  _ => 'Upcoming',
};

/// One schedule in a list.
class ScheduleCard extends StatelessWidget {
  const ScheduleCard(this.item, {super.key, required this.onTap});

  final ScheduleItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final closed = !item.isPending;
    final detail = [
      timeLabel(item.dueTime),
      item.kindLabel,
      if (item.isSupplier && item.amount != null) formatMoney(item.amount!),
    ].join(' · ');
    return AppCard(
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        item.title,
                        style: text.titleSmall?.copyWith(decoration: closed ? TextDecoration.lineThrough : null),
                      ),
                    ),
                    if (item.repeats)
                      const Padding(
                        padding: EdgeInsets.only(left: 6),
                        child: Icon(Icons.repeat, size: 16, semanticLabel: 'Repeats'),
                      ),
                  ],
                ),
                Text(detail, style: text.bodySmall),
                Text(
                  item.plotName ?? (item.isSupplier ? item.supplierName ?? 'Company' : 'General'),
                  style: text.labelMedium,
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(stateLabel(item), style: text.labelMedium?.copyWith(color: stateColor(item.state))),
              if (item.priority == 'high' && item.isPending)
                Text('High', style: text.labelSmall?.copyWith(color: AppColors.danger)),
            ],
          ),
        ],
      ),
    );
  }
}

/// Says reminders are off, and asks Android for the permission, or sends the person to the settings if it was refused.
class ReminderPermissionBanner extends ConsumerStatefulWidget {
  const ReminderPermissionBanner({super.key});

  @override
  ConsumerState<ReminderPermissionBanner> createState() => _ReminderPermissionBannerState();
}

class _ReminderPermissionBannerState extends ConsumerState<ReminderPermissionBanner> {
  var _asked = false;

  Future<void> _allow() async {
    final platform = ref.read(notificationPlatformProvider);
    if (_asked) {
      await platform.openSettings();
    } else {
      await platform.requestPermission();
      _asked = true;
    }
    ref.invalidate(notificationsAllowedProvider);
  }

  @override
  Widget build(BuildContext context) {
    if (ref.watch(notificationsAllowedProvider).value != false) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Reminders are off on this phone. Allow notifications to be reminded when something is due.'),
            const SizedBox(height: 8),
            AppButton.secondary(
              label: _asked ? 'Open notification settings' : 'Allow notifications',
              onPressed: _allow,
            ),
          ],
        ),
      ),
    );
  }
}

/// A time of day that may be left empty, which means "all day". Values are `HH:MM`.
class TimeField extends StatelessWidget {
  const TimeField({super.key, required this.label, required this.value, required this.onChanged});

  final String label;
  final String? value;
  final ValueChanged<String?> onChanged;

  Future<void> _pick(BuildContext context) async {
    final current = value == null
        ? const TimeOfDay(hour: 9, minute: 0)
        : TimeOfDay(hour: int.parse(value!.substring(0, 2)), minute: int.parse(value!.substring(3, 5)));
    final picked = await showTimePicker(context: context, initialTime: current);
    if (picked != null) {
      onChanged('${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}');
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: Theme.of(context).textTheme.labelLarge),
      const SizedBox(height: 8),
      InkWell(
        onTap: () => _pick(context),
        child: InputDecorator(
          decoration: InputDecoration(
            suffixIcon: value == null
                ? const Icon(Icons.schedule)
                : IconButton(tooltip: 'Clear $label', icon: const Icon(Icons.close), onPressed: () => onChanged(null)),
          ),
          child: Text(timeLabel(value)),
        ),
      ),
    ],
  );
}

/// A supplier found by name, for a payment due reminder.
Future<Supplier?> pickReminderSupplier(BuildContext context, WidgetRef ref) {
  final api = ref.read(suppliersApiProvider);
  return pickFrom<Supplier>(
    context,
    title: 'Choose a supplier',
    find: (search) async =>
        SupplierList.fromJson(await api.list((search: search, status: 'active', owing: false), 1)).items,
    name: (s) => s.name,
    detail: (s) => s.roleLabel,
  );
}

/// A plot for a schedule or a filter. "General" is a schedule with no plot, such as an office task.
Future<PlotChoice?> pickSchedulePlot(BuildContext context, WidgetRef ref, {required bool includeAll}) =>
    pickFrom<PlotChoice>(
      context,
      title: includeAll ? 'Filter by plot' : 'Choose the plot',
      find: (search) async => [
        for (final choice in await findPlotChoices(ref, search, includeAll: includeAll))
          if (choice.id == 'general')
            const PlotChoice('general', 'General (no plot)', 'Office, company or supplier tasks')
          else if (choice.id == null)
            const PlotChoice(null, 'All plots', 'Every plot and general')
          else
            choice,
      ],
      name: (choice) => choice.name,
      detail: (choice) => choice.detail,
    );
