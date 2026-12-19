import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'reminder_notifier.dart';

/// The Android notification system, through flutter_local_notifications. Reminders are set in the Asia/Kolkata zone.
class LocalNotificationPlatform implements NotificationPlatform {
  LocalNotificationPlatform() : _plugin = FlutterLocalNotificationsPlugin();

  static const _channel = AndroidNotificationDetails(
    'reminders',
    'Reminders',
    channelDescription: 'Site visits, inspections, tasks and supplier due dates',
    importance: Importance.high,
    priority: Priority.high,
  );

  final FlutterLocalNotificationsPlugin _plugin;
  var _ready = false;

  AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

  @override
  Future<void> init(void Function(String payload) onTap) async {
    if (_ready) return;
    tzdata.initializeTimeZones();
    await _plugin.initialize(
      settings: const InitializationSettings(android: AndroidInitializationSettings('@drawable/ic_notification')),
      onDidReceiveNotificationResponse: (response) {
        final payload = response.payload;
        if (payload != null && payload.isNotEmpty) onTap(payload);
      },
    );
    _ready = true;
  }

  @override
  Future<String?> launchPayload() async {
    final details = await _plugin.getNotificationAppLaunchDetails();
    return details?.didNotificationLaunchApp == true ? details?.notificationResponse?.payload : null;
  }

  @override
  Future<bool> isAllowed() async => await _android?.areNotificationsEnabled() ?? false;

  @override
  Future<bool> requestPermission() async => await _android?.requestNotificationsPermission() ?? false;

  @override
  Future<void> openSettings() async {
    await _plugin.openAppNotificationSettings();
  }

  @override
  Future<Set<int>> pendingIds() async => {for (final p in await _plugin.pendingNotificationRequests()) p.id};

  @override
  Future<void> schedule(ReminderRequest request) {
    final india = tz.getLocation('Asia/Kolkata');
    final at = request.at;
    return _plugin.zonedSchedule(
      id: request.id,
      scheduledDate: tz.TZDateTime(india, at.year, at.month, at.day, at.hour, at.minute),
      notificationDetails: const NotificationDetails(android: _channel),
      // A few minutes' slack is fine for a reminder, and it needs no special "alarms" permission from the user.
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      title: request.title,
      body: request.body,
      payload: request.payload,
    );
  }

  @override
  Future<void> cancel(int id) => _plugin.cancel(id: id);
}
