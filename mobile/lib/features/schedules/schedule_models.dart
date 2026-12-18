// What the schedules endpoints send: the admin's own tasks and visits, and the supplier due-date reminders that already
// exist. Nothing here pays anyone.
Map<String, dynamic> _map(Object? json) => (json! as Map).cast<String, dynamic>();

const kindLabels = {
  'construction_activity': 'Construction activity',
  'site_visit': 'Site visit',
  'inspection': 'Inspection',
  'task': 'Task',
  'supplier_due': 'Supplier payment due',
};

/// The kinds a person can choose when adding a schedule. Supplier reminders have their own form.
const scheduleKinds = ['construction_activity', 'site_visit', 'inspection', 'task'];

const priorityLabels = {'high': 'High', 'normal': 'Normal', 'low': 'Low'};
const repeatLabels = {
  'none': 'Does not repeat',
  'daily': 'Every day',
  'weekly': 'Every week',
  'monthly': 'Every month',
};

/// "Remind me" choices, in minutes before the time (all-day ones ring at 9:00 on the day).
const leadChoices = {0: 'At the time', 15: '15 minutes before', 60: '1 hour before', 1440: '1 day before'};

/// The tabs of the schedules screen, in the order shown. `view` is what the server is asked for.
const scheduleViews = {
  'upcoming': 'Upcoming',
  'overdue': 'Overdue',
  'completed': 'Completed',
  'cancelled': 'Cancelled',
  'calendar': 'Calendar',
};

/// What the list is narrowed to. Null means no narrowing; [plotId] may be `general` for schedules with no plot.
typedef ScheduleQuery = ({String view, String? kind, String? plotId, String? priority, String search});

const upcomingSchedules = (view: 'upcoming', kind: null, plotId: null, priority: null, search: '');

class ScheduleItem {
  ScheduleItem.fromJson(Object? json) : this._(_map(json));

  ScheduleItem._(Map<String, dynamic> map)
    : source = map['source'] as String,
      id = map['id'] as String,
      kind = map['kind'] as String,
      title = map['title'] as String,
      description = map['description'] as String?,
      plotId = map['plotId'] as String?,
      plotName = map['plotName'] as String?,
      dueDate = map['dueDate'] as String,
      dueTime = map['dueTime'] as String?,
      priority = map['priority'] as String,
      status = map['status'] as String,
      state = map['state'] as String,
      recurrence = map['recurrence'] as String,
      recurrenceUntil = map['recurrenceUntil'] as String?,
      remindBeforeMinutes = map['remindBeforeMinutes'] as int,
      lastCompletedOn = map['lastCompletedOn'] as String?,
      amount = map['amount'] as String?,
      supplierId = map['supplierId'] as String?,
      supplierName = map['supplierName'] as String?,
      settledAutomatically = map['auto'] as bool? ?? false,
      completedAt = map['completedAt'] == null ? null : DateTime.parse(map['completedAt'] as String),
      cancelledAt = map['cancelledAt'] == null ? null : DateTime.parse(map['cancelledAt'] as String);

  /// `schedule`, or `supplier` for a payment reminder.
  final String source, id, kind, title, dueDate, priority, status, recurrence;

  /// overdue, today, upcoming, completed or cancelled, worked out by the server on the India clock.
  final String state;
  final String? description,
      plotId,
      plotName,
      dueTime,
      recurrenceUntil,
      lastCompletedOn,
      amount,
      supplierId,
      supplierName;
  final int remindBeforeMinutes;
  final bool settledAutomatically;
  final DateTime? completedAt, cancelledAt;

  bool get isSupplier => source == 'supplier';
  bool get isPending => status == 'pending';
  bool get repeats => recurrence != 'none';
  String get kindLabel => kindLabels[kind] ?? kind;
}

class ScheduleList {
  const ScheduleList(this.items, this.total);

  factory ScheduleList.fromJson(Object? json) {
    final map = _map(json);
    return ScheduleList((map['items'] as List).map(ScheduleItem.fromJson).toList(), map['total'] as int);
  }

  final List<ScheduleItem> items;
  final int total;
}

class ScheduleSummary {
  ScheduleSummary.fromJson(Object? json) : this._(_map(json));

  ScheduleSummary._(Map<String, dynamic> map)
    : overdue = map['overdue'] as int,
      dueToday = map['dueToday'] as int,
      thisWeek = map['thisWeek'] as int,
      upcoming = map['upcoming'] as int,
      completed = map['completed'] as int,
      highPriority = map['highPriority'] as int;

  final int overdue, dueToday, thisWeek, upcoming, completed, highPriority;
}

/// A time as shown to people: "4:30 PM", or "All day".
String timeLabel(String? time) {
  if (time == null) return 'All day';
  final parts = time.split(':');
  final hour = int.parse(parts[0]);
  final suffix = hour >= 12 ? 'PM' : 'AM';
  final twelve = hour % 12 == 0 ? 12 : hour % 12;
  return '$twelve:${parts[1]} $suffix';
}
