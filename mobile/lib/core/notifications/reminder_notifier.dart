// Local reminders: what should ring and when, kept apart from the Android plugin so the rules can be tested.
// Times are the wall clock in India (Asia/Kolkata), as the server stores them, whatever time zone the phone is set to.

/// One thing to remind about: a schedule on one date. [date] is YYYY-MM-DD, [time] is HH:MM or null for all day.
class ReminderInput {
  const ReminderInput({
    required this.scheduleId,
    required this.date,
    required this.time,
    required this.leadMinutes,
    required this.title,
    required this.body,
  });

  final String scheduleId, date, title, body;
  final String? time;
  final int leadMinutes;
}

/// A reminder to put on the phone, with its wall-clock moment in India.
class ReminderRequest {
  const ReminderRequest({
    required this.id,
    required this.at,
    required this.title,
    required this.body,
    required this.payload,
  });

  /// The same schedule on the same date always has the same id, so asking twice replaces the first and never doubles it.
  final int id;
  final DateTime at;
  final String title, body, payload;
}

/// What the phone's notification system can do. The real one wraps the Android plugin.
abstract class NotificationPlatform {
  Future<void> init(void Function(String payload) onTap);

  /// The schedule id of the notification that opened the app, once, or null.
  Future<String?> launchPayload();

  Future<bool> isAllowed();

  /// Asks Android for the notification permission. False when it was refused.
  Future<bool> requestPermission();

  Future<void> openSettings();

  Future<Set<int>> pendingIds();

  Future<void> schedule(ReminderRequest request);

  Future<void> cancel(int id);
}

class SyncResult {
  const SyncResult({required this.scheduled, required this.cancelled, required this.allowed});

  final int scheduled, cancelled;
  final bool allowed;
}

/// How far ahead reminders are put on the phone, and the most of them. Android keeps a limited number of alarms.
const reminderHorizonDays = 60;
const maxReminders = 60;

/// All-day schedules ring at this hour on their day.
const allDayHour = 9;

/// A stable id: FNV-1a over the schedule id and date, kept within a positive 31-bit number.
int reminderId(String scheduleId, String date) {
  var hash = 0x811c9dc5;
  for (final unit in '$scheduleId|$date'.codeUnits) {
    hash = ((hash ^ unit) * 0x01000193) & 0xffffffff;
  }
  return hash & 0x7fffffff;
}

/// The moment (India wall clock) a reminder should ring: its time, or 9:00 for an all-day one, less the lead.
DateTime reminderMoment(ReminderInput input) {
  final day = DateTime.parse(input.date);
  final parts = (input.time ?? '$allDayHour:00').split(':');
  final at = DateTime.utc(day.year, day.month, day.day, int.parse(parts[0]), int.parse(parts[1]));
  return at.subtract(Duration(minutes: input.leadMinutes));
}

/// The India wall clock now, as a UTC-flagged DateTime so it is never shifted by the phone's own zone.
DateTime nowInIndia([DateTime? instant]) =>
    (instant ?? DateTime.now()).toUtc().add(const Duration(hours: 5, minutes: 30));

class ReminderNotifier {
  ReminderNotifier(this.platform, {DateTime Function()? clock}) : _clock = clock ?? nowInIndia;

  final NotificationPlatform platform;
  final DateTime Function() _clock;

  /// Makes the phone's pending reminders match [items] exactly: new and changed ones are put in, ones that no longer
  /// apply (cancelled, completed, moved, edited away) are removed, and nothing rings twice.
  Future<SyncResult> sync(List<ReminderInput> items) async {
    final allowed = await platform.isAllowed();
    final now = _clock();
    final horizon = now.add(const Duration(days: reminderHorizonDays));
    final wanted = <int, ReminderRequest>{};
    for (final item in items) {
      final at = reminderMoment(item);
      if (!at.isAfter(now) || at.isAfter(horizon)) continue;
      final id = reminderId(item.scheduleId, item.date);
      wanted[id] = ReminderRequest(id: id, at: at, title: item.title, body: item.body, payload: item.scheduleId);
    }
    final soonest = (wanted.values.toList()..sort((a, b) => a.at.compareTo(b.at))).take(maxReminders).toList();
    final keep = {for (final r in soonest) r.id};

    var cancelled = 0;
    for (final id in await platform.pendingIds()) {
      if (!allowed || !keep.contains(id)) {
        await platform.cancel(id);
        cancelled++;
      }
    }
    if (!allowed) return SyncResult(scheduled: 0, cancelled: cancelled, allowed: false);
    for (final request in soonest) {
      await platform.schedule(request);
    }
    return SyncResult(scheduled: soonest.length, cancelled: cancelled, allowed: true);
  }
}
