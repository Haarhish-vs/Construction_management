import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/router.dart';
import '../../core/notifications/local_notification_platform.dart';
import '../../core/notifications/reminder_notifier.dart';
import '../auth/auth_controller.dart';
import 'schedule_models.dart';
import 'schedule_providers.dart';

/// The phone's notification system. Tests replace it.
final notificationPlatformProvider = Provider<NotificationPlatform>((ref) => LocalNotificationPlatform());

final reminderNotifierProvider = Provider<ReminderNotifier>(
  (ref) => ReminderNotifier(ref.watch(notificationPlatformProvider)),
);

/// Whether Android lets this app show notifications. Asked again after the permission is requested.
final notificationsAllowedProvider = FutureProvider.autoDispose<bool>(
  (ref) => ref.watch(notificationPlatformProvider).isAllowed(),
);

/// Keeps the phone's reminders matched to the schedules for the next 60 days: whenever they are fetched (or read from
/// the saved copy) and whenever the permission changes. It only sets alarms on this phone; it changes nothing on the server.
final reminderSyncProvider = Provider<void>((ref) {
  final today = nowInIndia();
  final from = DateFormat('yyyy-MM-dd').format(today);
  final to = DateFormat('yyyy-MM-dd').format(today.add(const Duration(days: reminderHorizonDays)));
  final notifier = ref.watch(reminderNotifierProvider);
  final signedIn = ref.watch(authProvider) is SignedIn;

  Future<void> run(List<ScheduleItem>? items) async {
    if (items == null) return;
    try {
      await notifier.sync([
        for (final e in items)
          if (e.isPending) reminderFor(e),
      ]);
    } catch (_) {
      // A reminder that cannot be set must not break the screen; the next change tries again.
    }
  }

  if (!signedIn) {
    // Signed out: nothing of the business should ring on the phone, so every reminder is removed.
    run(const []);
    return;
  }
  ref.listen(occurrencesProvider((from, to)), (_, next) => run(next.value?.data), fireImmediately: true);
  ref.listen(notificationsAllowedProvider, (_, next) {
    if (next.value == true) run(ref.read(occurrencesProvider((from, to))).value?.data);
  });
});

/// Opens the notification system once, and sends a tap on a reminder to its schedule, also when the tap started the app.
Future<void> startReminderTaps(WidgetRef ref) async {
  final platform = ref.read(notificationPlatformProvider);
  void open(String id) => ref.read(routerProvider).push('/schedules/$id');
  await platform.init(open);
  final launched = await platform.launchPayload();
  if (launched != null) open(launched);
}
