import 'package:construction_management/core/errors/api_exception.dart';
import 'package:construction_management/core/notifications/reminder_notifier.dart';
import 'package:construction_management/data/remote/api/schedules_api.dart';
import 'package:construction_management/features/schedules/schedule_models.dart';
import 'package:intl/intl.dart';

/// A date [days] from today in India, as the app and the server both see it.
String inDays(int days) => DateFormat('yyyy-MM-dd').format(nowInIndia().add(Duration(days: days)));

Map<String, Object?> scheduleJson(
  String id, {
  String source = 'schedule',
  String kind = 'task',
  String title = 'Buy tools',
  String? description,
  String? plotId,
  String? plotName,
  String? date,
  String? time,
  String priority = 'normal',
  String status = 'pending',
  String state = 'upcoming',
  String recurrence = 'none',
  String? until,
  int lead = 0,
  String? amount,
  String? supplierId,
  String? supplierName,
  bool auto = false,
}) => {
  'source': source,
  'id': id,
  'kind': kind,
  'title': title,
  'description': description,
  'plotId': plotId,
  'plotName': plotName,
  'dueDate': date ?? inDays(3),
  'dueTime': time,
  'priority': priority,
  'status': status,
  'state': state,
  'recurrence': recurrence,
  'recurrenceUntil': until,
  'remindBeforeMinutes': lead,
  'lastCompletedOn': null,
  'completedAt': status == 'completed' ? '2026-12-17T10:00:00.000Z' : null,
  'cancelledAt': status == 'cancelled' ? '2026-12-17T10:00:00.000Z' : null,
  'amount': amount,
  'supplierId': supplierId,
  'supplierName': supplierName,
  'auto': auto,
  'createdAt': '2026-12-10T10:00:00.000Z',
  'updatedAt': '2026-12-10T10:00:00.000Z',
};

/// The schedule endpoints with items held in memory. It filters and pages the way the server does.
class FakeSchedulesApi implements SchedulesApi {
  var rows = <Map<String, Object?>>[
    scheduleJson(
      '1',
      kind: 'site_visit',
      title: 'Slab check',
      plotId: 'a',
      plotName: 'Plot 7',
      date: inDays(0),
      time: '23:30',
      priority: 'high',
      state: 'today',
      lead: 60,
    ),
    scheduleJson(
      '2',
      source: 'supplier',
      kind: 'supplier_due',
      title: 'Pay Cauvery Traders',
      date: inDays(2),
      amount: '12500.00',
      supplierId: 's1',
      supplierName: 'Cauvery Traders',
      description: 'Cement bill',
    ),
    scheduleJson('3', title: 'Buy tools', date: inDays(4), recurrence: 'weekly'),
    scheduleJson(
      '4',
      kind: 'inspection',
      title: 'Inspect shuttering',
      plotId: 'b',
      plotName: 'Plot 5',
      date: inDays(-3),
      state: 'overdue',
    ),
    scheduleJson('5', title: 'Order cement', date: inDays(-5), status: 'completed', state: 'completed'),
    scheduleJson(
      '6',
      title: 'Old visit',
      kind: 'site_visit',
      date: inDays(-6),
      status: 'cancelled',
      state: 'cancelled',
    ),
  ];
  ApiException? failure;
  ApiException? refusal;
  final calls = <String>[];
  Map<String, Object?>? sent;

  Future<T> _answer<T>(String call, T value) async {
    calls.add(call);
    if (failure case final error?) throw error;
    return value;
  }

  Future<Object?> _write(String call, Map<String, Object?>? body, Object? value) async {
    sent = body;
    calls.add(call);
    if (refusal case final error?) throw error;
    return value;
  }

  Map<String, Object?> _row(String id) => rows.firstWhere(
    (row) => row['id'] == id,
    orElse: () =>
        throw const ApiException(ApiFailure.server, 'The schedule was not found', code: 'NOT_FOUND', status: 404),
  );

  @override
  Future<Object?> list(ScheduleQuery query, int page, {int limit = SchedulesApi.pageSize}) {
    final term = query.search.toLowerCase();
    bool inView(Map<String, Object?> row) => switch (query.view) {
      'upcoming' => row['status'] == 'pending' && row['state'] != 'overdue',
      'overdue' => row['state'] == 'overdue',
      'completed' => row['status'] == 'completed',
      'cancelled' => row['status'] == 'cancelled',
      _ => true,
    };
    final found = [
      for (final row in rows)
        if (inView(row) &&
            (query.kind == null || row['kind'] == query.kind) &&
            (query.priority == null || row['priority'] == query.priority) &&
            (query.plotId == null ||
                (query.plotId == 'general' ? row['plotId'] == null : row['plotId'] == query.plotId)) &&
            (term.isEmpty ||
                [
                  row['title'],
                  row['description'],
                  row['plotName'],
                  row['supplierName'],
                ].whereType<String>().join(' ').toLowerCase().contains(term)))
          row,
    ]..sort((a, b) => (a['dueDate']! as String).compareTo(b['dueDate']! as String));
    final items = found.skip((page - 1) * limit).take(limit).toList();
    return _answer('list ${query.view} ${query.kind} ${query.plotId} ${query.priority} ${query.search} $page', {
      'items': items,
      'total': found.length,
    });
  }

  @override
  Future<Object?> summary() => _answer('summary', {
    'overdue': 1,
    'dueToday': 1,
    'thisWeek': 3,
    'upcoming': 3,
    'completed': 1,
    'highPriority': 1,
  });

  @override
  Future<Object?> occurrences(String from, String to) => _answer('occurrences $from $to', [
    for (final row in rows)
      if (row['status'] != 'cancelled' &&
          (row['dueDate']! as String).compareTo(from) >= 0 &&
          (row['dueDate']! as String).compareTo(to) <= 0)
        row,
  ]);

  @override
  Future<Object?> item(String id) => _answer('item $id', _row(id));

  @override
  Future<Object?> create(Map<String, Object?> body) async {
    final row = scheduleJson(
      '9',
      title: body['title']! as String,
      kind: body['kind']! as String,
      date: body['dueDate']! as String,
      time: body['dueTime'] as String?,
      priority: body['priority']! as String,
      recurrence: body['recurrence']! as String,
      plotId: body['plotId'] as String?,
    );
    final saved = await _write('create', body, row);
    rows.add(row);
    return saved;
  }

  @override
  Future<Object?> createSupplierReminder(Map<String, Object?> body) async {
    final row = scheduleJson(
      '8',
      source: 'supplier',
      kind: 'supplier_due',
      title: 'Pay Cauvery Traders',
      date: body['dueDate']! as String,
      amount: body['amount']! as String,
      supplierId: body['supplierId']! as String,
      supplierName: 'Cauvery Traders',
    );
    final saved = await _write('createSupplierReminder', body, row);
    rows.add(row);
    return saved;
  }

  Future<Object?> _change(String id, String call, Map<String, Object?>? body, Map<String, Object?> changes) async {
    final current = _row(id);
    final next = {...current, ...changes};
    final saved = await _write(call, body, next);
    rows[rows.indexOf(current)] = next;
    return saved;
  }

  @override
  Future<Object?> update(String id, Map<String, Object?> body) => _change(id, 'update $id', body, body);

  @override
  Future<Object?> reschedule(String id, Map<String, Object?> body) => _change(id, 'reschedule $id', body, body);

  @override
  Future<Object?> complete(String id) => _change(id, 'complete $id', null, {
    'status': 'completed',
    'state': 'completed',
    'completedAt': '2026-12-18T10:00:00.000Z',
  });

  @override
  Future<Object?> cancel(String id) => _change(id, 'cancel $id', null, {
    'status': 'cancelled',
    'state': 'cancelled',
    'cancelledAt': '2026-12-18T10:00:00.000Z',
  });
}

/// The phone's notification system, recording what was asked of it.
class FakeNotificationPlatform implements NotificationPlatform {
  FakeNotificationPlatform({this.allowed = true});

  bool allowed;
  bool grantsOnRequest = true;
  final pending = <int, ReminderRequest>{};
  final scheduledEver = <int>[];
  final cancelledEver = <int>[];
  var requests = 0;
  var settingsOpened = 0;
  var initialised = false;
  String? launched;
  void Function(String payload)? tap;

  @override
  Future<void> init(void Function(String payload) onTap) async {
    initialised = true;
    tap = onTap;
  }

  @override
  Future<String?> launchPayload() async {
    final payload = launched;
    launched = null;
    return payload;
  }

  @override
  Future<bool> isAllowed() async => allowed;

  @override
  Future<bool> requestPermission() async {
    requests++;
    allowed = grantsOnRequest;
    return allowed;
  }

  @override
  Future<void> openSettings() async => settingsOpened++;

  @override
  Future<Set<int>> pendingIds() async => pending.keys.toSet();

  @override
  Future<void> schedule(ReminderRequest request) async {
    pending[request.id] = request;
    scheduledEver.add(request.id);
  }

  @override
  Future<void> cancel(int id) async {
    pending.remove(id);
    cancelledEver.add(id);
  }
}
