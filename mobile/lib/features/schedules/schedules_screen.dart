import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:table_calendar/table_calendar.dart';

import '../../core/network/connection.dart';
import '../../core/notifications/reminder_notifier.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/app_loader.dart';
import '../../core/widgets/cached_data_view.dart';
import '../../core/widgets/error_view.dart';
import '../plots/plot_providers.dart';
import '../plots/plot_widgets.dart';
import 'schedule_models.dart';
import 'schedule_providers.dart';
import 'schedule_widgets.dart';

/// Schedules and reminders: a list (Upcoming, Overdue, Completed, Cancelled) or a calendar, narrowed by kind, priority,
/// plot and text. A plot's page opens it for that plot ([plotId]).
class SchedulesScreen extends ConsumerStatefulWidget {
  const SchedulesScreen({super.key, this.plotId, this.initialView = 'upcoming'});

  final String? plotId;

  /// The tab shown first: `upcoming`, `overdue`, `completed`, `cancelled` or `calendar`.
  final String initialView;

  @override
  ConsumerState<SchedulesScreen> createState() => _SchedulesScreenState();
}

class _SchedulesScreenState extends ConsumerState<SchedulesScreen> {
  Timer? _typing;
  late String? _plotId = widget.plotId;
  String? _plotName;
  String? _kind, _priority;
  var _search = '';
  late var _view = scheduleViews.containsKey(widget.initialView) ? widget.initialView : 'upcoming';
  var _pages = 1;

  ScheduleQuery get _query => (view: _view, kind: _kind, plotId: _plotId, priority: _priority, search: _search);

  @override
  void dispose() {
    _typing?.cancel();
    super.dispose();
  }

  void _refresh() {
    ref.read(connectionProvider.notifier).check();
    setState(() => _pages = 1);
    ref.invalidate(schedulesProvider);
    ref.invalidate(scheduleSummaryProvider);
    ref.invalidate(occurrencesProvider);
  }

  void _narrow(VoidCallback change) => setState(() {
    change();
    _pages = 1;
  });

  Future<void> _choosePlot() async {
    final choice = await pickSchedulePlot(context, ref, includeAll: true);
    if (choice == null || !mounted) return;
    _narrow(() {
      _plotId = choice.id;
      _plotName = choice.id == null ? null : choice.name;
    });
  }

  @override
  Widget build(BuildContext context) {
    final online = ref.watch(isOnlineProvider);
    final fixed = widget.plotId != null;
    final plotName = _plotId == null ? null : (_plotName ?? ref.watch(plotProvider(_plotId!)).value?.data.plot.name);
    final summary = ref.watch(scheduleSummaryProvider).value?.data;
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: Text(fixed && plotName != null ? 'Schedules · $plotName' : 'Schedules and reminders')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const ReminderPermissionBanner(),
          if (summary != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Row(
                children: [
                  _count('Overdue', summary.overdue, summary.overdue > 0 ? AppColors.danger : AppColors.muted),
                  _count('Today', summary.dueToday, AppColors.goldDeep),
                  _count('This week', summary.thisWeek, AppColors.ink),
                ],
              ),
            ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
            child: Row(
              children: [
                for (final MapEntry(:key, value: label) in scheduleViews.entries)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(label),
                      selected: _view == key,
                      onSelected: (_) => _narrow(() => _view = key),
                    ),
                  ),
              ],
            ),
          ),
          if (_view != 'calendar') ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
              child: TextField(
                onChanged: (value) {
                  _typing?.cancel();
                  _typing = Timer(const Duration(milliseconds: 400), () => _narrow(() => _search = value.trim()));
                },
                textInputAction: TextInputAction.search,
                decoration: const InputDecoration(hintText: 'Search schedules', prefixIcon: Icon(Icons.search)),
              ),
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
              child: Row(
                children: [
                  _filter('Kind', _kind, {
                    '': 'All kinds',
                    ...kindLabels,
                  }, (value) => _narrow(() => _kind = value.isEmpty ? null : value)),
                  _filter('Priority', _priority, {
                    '': 'Any priority',
                    ...priorityLabels,
                  }, (value) => _narrow(() => _priority = value.isEmpty ? null : value)),
                  if (!fixed)
                    InputChip(
                      label: Text(
                        _plotId == null
                            ? 'All plots'
                            : _plotId == 'general'
                            ? 'General'
                            : 'Plot: $plotName',
                      ),
                      onPressed: _choosePlot,
                      onDeleted: _plotId == null ? null : () => _narrow(() => _plotId = null),
                    ),
                ],
              ),
            ),
          ],
          Expanded(
            child: _view == 'calendar' ? _CalendarView(plotId: _plotId, online: online) : _list(online, text),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!online) const OfflineNote(),
                AppButton(
                  label: 'Add schedule',
                  onPressed: online
                      ? () => context.push(
                          '/schedules/new${_plotId == null || _plotId == 'general' ? '' : '?plotId=$_plotId'}',
                        )
                      : null,
                ),
                const SizedBox(height: 8),
                AppButton.secondary(
                  label: 'Add supplier payment reminder',
                  onPressed: online ? () => context.push('/schedules/supplier/new') : null,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _count(String label, int value, Color color) => Expanded(
    child: AppCard(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
      child: Column(
        children: [
          Text('$value', style: Theme.of(context).textTheme.titleMedium?.copyWith(color: color)),
          Text(label, style: Theme.of(context).textTheme.labelSmall),
        ],
      ),
    ),
  );

  // An empty text stands for "no filter": a menu choice of null would count as dismissing the menu.
  Widget _filter(String label, String? value, Map<String, String> options, ValueChanged<String> onChanged) => Padding(
    padding: const EdgeInsets.only(right: 8),
    child: PopupMenuButton<String>(
      tooltip: label,
      onSelected: onChanged,
      itemBuilder: (context) => [
        for (final MapEntry(:key, value: name) in options.entries) PopupMenuItem(value: key, child: Text(name)),
      ],
      child: Chip(
        label: Text(value == null ? label : options[value]!),
        backgroundColor: value == null ? null : AppColors.goldLight,
        avatar: const Icon(Icons.arrow_drop_down, size: 18),
      ),
    ),
  );

  Widget _list(bool online, TextTheme text) {
    final values = [for (var page = 1; page <= _pages; page++) ref.watch(schedulesProvider((_query, page)))];
    final first = values.first;
    final last = values.last;
    final items = [for (final v in values) ...?v.value?.data.items];
    final total = first.value?.data.total ?? 0;
    final filtered =
        _search.isNotEmpty || _kind != null || _priority != null || (_plotId != null && widget.plotId == null);
    return CachedDataView<ScheduleList>(
      value: first,
      online: online,
      onRefresh: _refresh,
      builder: (context, _) => ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        children: [
          if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                filtered
                    ? 'Nothing matches.'
                    : switch (_view) {
                        'upcoming' => 'Nothing coming up. Add a schedule.',
                        'overdue' => 'Nothing is overdue.',
                        'completed' => 'Nothing has been completed yet.',
                        _ => 'Nothing has been cancelled.',
                      },
                textAlign: TextAlign.center,
              ),
            ),
          for (var i = 0; i < items.length; i++) ...[
            if (i == 0 || items[i].dueDate != items[i - 1].dueDate)
              Padding(
                padding: EdgeInsets.only(top: i == 0 ? 0 : 12, bottom: 8),
                child: Text(dayHeading(items[i].dueDate), style: text.titleSmall),
              ),
            ScheduleCard(items[i], onTap: () => context.push('/schedules/${items[i].id}')),
            const SizedBox(height: 8),
          ],
          if (last.hasError && !last.isLoading)
            ErrorView(error: last.error!, onRetry: _refresh)
          else if (last.value == null)
            const AppLoader()
          else if (items.length < total) ...[
            Text('Showing ${items.length} of $total', textAlign: TextAlign.center),
            const SizedBox(height: 8),
            AppButton.secondary(label: 'Load more', onPressed: () => setState(() => _pages++)),
          ],
        ],
      ),
    );
  }
}

/// A month calendar with a dot on each day that has something, and that day's schedules underneath. Repeats show on
/// every date they fall on.
class _CalendarView extends ConsumerStatefulWidget {
  const _CalendarView({required this.plotId, required this.online});

  final String? plotId;
  final bool online;

  @override
  ConsumerState<_CalendarView> createState() => _CalendarViewState();
}

class _CalendarViewState extends ConsumerState<_CalendarView> {
  late DateTime _focused = nowInIndia();
  late DateTime _selected = _focused;

  static final _day = DateFormat('yyyy-MM-dd');

  @override
  Widget build(BuildContext context) {
    final from = DateTime.utc(_focused.year, _focused.month, 1);
    final to = DateTime.utc(_focused.year, _focused.month + 1, 0);
    final value = ref.watch(occurrencesProvider((_day.format(from), _day.format(to))));
    final all = value.value?.data ?? const <ScheduleItem>[];
    final items = widget.plotId == null || widget.plotId == 'general'
        ? all
        : all.where((e) => e.plotId == widget.plotId).toList();
    final byDay = <String, List<ScheduleItem>>{};
    for (final item in items) {
      byDay.putIfAbsent(item.dueDate, () => []).add(item);
    }
    final key = _day.format(_selected);
    final text = Theme.of(context).textTheme;
    return CachedDataView<List<ScheduleItem>>(
      value: value,
      online: widget.online,
      onRefresh: () => ref.invalidate(occurrencesProvider),
      builder: (context, _) => ListView(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
        children: [
          TableCalendar<ScheduleItem>(
            firstDay: DateTime.utc(2020),
            lastDay: DateTime.utc(2100),
            focusedDay: _focused,
            selectedDayPredicate: (day) => isSameDay(day, _selected),
            startingDayOfWeek: StartingDayOfWeek.monday,
            calendarFormat: CalendarFormat.month,
            availableCalendarFormats: const {CalendarFormat.month: 'Month'},
            eventLoader: (day) => byDay[_day.format(day)] ?? const [],
            onDaySelected: (selected, focused) => setState(() {
              _selected = selected;
              _focused = focused;
            }),
            onPageChanged: (focused) => setState(() => _focused = focused),
            calendarStyle: const CalendarStyle(
              selectedDecoration: BoxDecoration(color: AppColors.navy, shape: BoxShape.circle),
              todayDecoration: BoxDecoration(color: AppColors.goldLight, shape: BoxShape.circle),
              todayTextStyle: TextStyle(color: AppColors.ink),
              markerDecoration: BoxDecoration(color: AppColors.gold, shape: BoxShape.circle),
            ),
            headerStyle: const HeaderStyle(formatButtonVisible: false, titleCentered: true),
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text(dayHeading(key), style: text.titleSmall),
          ),
          const SizedBox(height: 8),
          if ((byDay[key] ?? const []).isEmpty)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('Nothing on this day.', textAlign: TextAlign.center),
            ),
          for (final item in byDay[key] ?? const <ScheduleItem>[]) ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: ScheduleCard(item, onTap: () => context.push('/schedules/${item.id}')),
            ),
            const SizedBox(height: 8),
          ],
        ],
      ),
    );
  }
}
