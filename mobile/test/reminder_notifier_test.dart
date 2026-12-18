import 'package:construction_management/core/notifications/reminder_notifier.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:construction_management/features/schedules/schedule_widgets.dart';

import 'schedule_fakes.dart';

ReminderInput input(String id, String date, {String? time, int lead = 0, String title = 'T'}) =>
    ReminderInput(scheduleId: id, date: date, time: time, leadMinutes: lead, title: title, body: 'B');

void main() {
  // 18 December 2026, 10:00 in India.
  final now = DateTime.utc(2026, 12, 18, 10, 0);
  late FakeNotificationPlatform platform;
  late ReminderNotifier notifier;

  setUp(() {
    platform = FakeNotificationPlatform();
    notifier = ReminderNotifier(platform, clock: () => now);
  });

  test('reads the India clock whatever zone the phone is in', () {
    // 20:00 UTC on 31 December is 01:30 on 1 January in India.
    expect(nowInIndia(DateTime.utc(2026, 12, 31, 20)), DateTime.utc(2027, 1, 1, 1, 30));
    expect(nowInIndia(DateTime.parse('2026-12-18T18:29:00Z')), DateTime.utc(2026, 12, 18, 23, 59));
    expect(nowInIndia(DateTime.parse('2026-12-18T18:30:00Z')), DateTime.utc(2026, 12, 19));
  });

  test('rings at the time given, at 9:00 for an all-day schedule, and earlier by the lead', () {
    expect(reminderMoment(input('a', '2026-12-20', time: '16:30')), DateTime.utc(2026, 12, 20, 16, 30));
    expect(reminderMoment(input('a', '2026-12-20')), DateTime.utc(2026, 12, 20, 9));
    expect(reminderMoment(input('a', '2026-12-20', time: '16:30', lead: 60)), DateTime.utc(2026, 12, 20, 15, 30));
    expect(reminderMoment(input('a', '2026-12-20', lead: 1440)), DateTime.utc(2026, 12, 19, 9), reason: 'a day before');
    expect(
      reminderMoment(input('a', '2026-12-20', time: '00:10', lead: 15)),
      DateTime.utc(2026, 12, 19, 23, 55),
      reason: 'across midnight',
    );
  });

  test('gives the same schedule on the same date the same id, and another date another id', () {
    expect(reminderId('abc', '2026-12-20'), reminderId('abc', '2026-12-20'));
    expect(reminderId('abc', '2026-12-20'), isNot(reminderId('abc', '2026-12-21')));
    expect(reminderId('abc', '2026-12-20'), isNot(reminderId('abd', '2026-12-20')));
    expect(
      reminderId('x' * 40, '2026-12-20'),
      inInclusiveRange(0, 0x7fffffff),
      reason: 'fits a 31-bit notification id',
    );
  });

  test('schedules what is ahead and skips what has passed or is too far off', () async {
    final result = await notifier.sync([
      input('past', '2026-12-18', time: '09:00'),
      input('now', '2026-12-18', time: '10:00'),
      input('soon', '2026-12-18', time: '10:01'),
      input('later', '2026-12-25'),
      input('far', '2027-03-01'),
    ]);
    expect(result.scheduled, 2);
    expect(platform.pending.values.map((r) => r.payload).toSet(), {'soon', 'later'});
    expect(platform.pending[reminderId('soon', '2026-12-18')]!.at, DateTime.utc(2026, 12, 18, 10, 1));
  });

  test('a lead that has already passed is not rung late', () async {
    await notifier.sync([input('a', '2026-12-18', time: '10:30', lead: 60)]);
    expect(platform.pending, isEmpty, reason: '09:30 is before now');
  });

  test('never rings twice: syncing again replaces, it does not add', () async {
    final items = [input('a', '2026-12-20', time: '09:00'), input('b', '2026-12-21')];
    await notifier.sync(items);
    await notifier.sync(items);
    await notifier.sync(items);
    expect(platform.pending.length, 2);
    expect(platform.cancelledEver, isEmpty, reason: 'nothing was removed');
    // A repeating schedule has one reminder per date, and a different date is a different reminder.
    await notifier.sync([input('r', '2026-12-20'), input('r', '2026-12-21'), input('r', '2026-12-20')]);
    expect(platform.pending.length, 2);
  });

  test('removes reminders that no longer apply: cancelled, completed, moved or edited away', () async {
    await notifier.sync([input('a', '2026-12-20'), input('b', '2026-12-21'), input('c', '2026-12-22')]);
    expect(platform.pending.length, 3);
    final result = await notifier.sync([input('a', '2026-12-20'), input('b', '2026-12-23')]);
    expect(result.cancelled, 2, reason: 'c is gone and b moved from the 21st');
    expect(platform.pending.keys.toSet(), {reminderId('a', '2026-12-20'), reminderId('b', '2026-12-23')});
    // An edit of the title or time replaces the same reminder.
    await notifier.sync([input('a', '2026-12-20', time: '14:00', title: 'New title'), input('b', '2026-12-23')]);
    expect(platform.pending[reminderId('a', '2026-12-20')]!.title, 'New title');
    expect(platform.pending[reminderId('a', '2026-12-20')]!.at, DateTime.utc(2026, 12, 20, 14));
    await notifier.sync(const []);
    expect(platform.pending, isEmpty);
  });

  test('keeps to the soonest sixty', () async {
    final items = [
      for (var i = 0; i < 80; i++)
        input('s$i', inDays(1 + i % 50), time: '${(i % 20 + 1).toString().padLeft(2, '0')}:00'),
    ];
    final result = await ReminderNotifier(platform, clock: nowInIndia).sync(items);
    expect(result.scheduled, maxReminders);
    expect(platform.pending.length, maxReminders);
  });

  test('without the permission nothing is set and anything left over is removed', () async {
    await notifier.sync([input('a', '2026-12-20')]);
    expect(platform.pending.length, 1);
    platform.allowed = false;
    final result = await notifier.sync([input('a', '2026-12-20'), input('b', '2026-12-21')]);
    expect(result.allowed, isFalse);
    expect(result.scheduled, 0);
    expect(platform.pending, isEmpty);
    platform.allowed = true;
    expect((await notifier.sync([input('a', '2026-12-20')])).scheduled, 1, reason: 'back on once allowed');
  });

  test('names the day relative to today on the India clock', () {
    final today = DateTime.utc(2026, 12, 18, 10);
    expect(dayHeading('2026-12-18', today: today), 'Today · Fri, 18 Dec 2026');
    expect(dayHeading('2026-12-19', today: today), 'Tomorrow · Sat, 19 Dec 2026');
    expect(dayHeading('2026-12-17', today: today), 'Yesterday · Thu, 17 Dec 2026');
    expect(dayHeading('2026-12-20', today: today), 'Sun, 20 Dec 2026', reason: 'two days ahead is just the date');
    expect(dayHeading('2027-01-01', today: DateTime.utc(2026, 12, 31, 23, 59)), 'Tomorrow · Fri, 1 Jan 2027');
  });
}
