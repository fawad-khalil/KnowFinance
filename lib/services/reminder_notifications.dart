import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

import 'reminders.dart';

/// Puts reminders on the device as notifications.
abstract class ReminderNotifications {
  /// Replaces every scheduled reminder with [plan]. Asks for permission
  /// the first time there is something to schedule.
  Future<void> reschedule(List<PlannedNotification> plan);
}

/// Does nothing: for tests and platforms without notifications.
class NoReminderNotifications implements ReminderNotifications {
  const NoReminderNotifications();

  @override
  Future<void> reschedule(List<PlannedNotification> plan) async {}
}

/// Local notifications through the OS scheduler, so they arrive with the
/// app closed. Nothing leaves the device.
class LocalReminderNotifications implements ReminderNotifications {
  final _plugin = FlutterLocalNotificationsPlugin();
  Future<void>? _ready;
  var _asked = false;

  static const _details = NotificationDetails(
    android: AndroidNotificationDetails(
      'payment_reminders',
      'Payment reminders',
      channelDescription: 'Upcoming bills, subscriptions and your own reminders',
    ),
    iOS: DarwinNotificationDetails(),
  );

  Future<void> _init() async {
    tz.initializeTimeZones();
    try {
      tz.setLocalLocation(tz.getLocation((await FlutterTimezone.getLocalTimezone()).identifier));
    } catch (e) {
      // Falls back to UTC; times may be off by the zone's offset.
      debugPrint('Could not read the time zone: $e');
    }
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        // Asked for later, when there is a reminder to send, not on launch.
        iOS: DarwinInitializationSettings(
            requestAlertPermission: false, requestBadgePermission: false, requestSoundPermission: false),
      ),
    );
  }

  Future<void> _askPermission() async {
    if (_asked) return;
    _asked = true;
    await _plugin
        .resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>()
        ?.requestPermissions(alert: true, badge: false, sound: true);
    await _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.requestNotificationsPermission();
  }

  @override
  Future<void> reschedule(List<PlannedNotification> plan) async {
    try {
      await (_ready ??= _init());
      await _plugin.cancelAll();
      if (plan.isEmpty) return;
      await _askPermission();
      for (final n in plan) {
        await _plugin.zonedSchedule(
          id: n.id,
          title: n.title,
          body: n.body,
          scheduledDate: tz.TZDateTime(tz.local, n.at.year, n.at.month, n.at.day, n.at.hour, n.at.minute),
          notificationDetails: _details,
          // Inexact needs no special permission; a few minutes late is fine.
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        );
      }
    } catch (e) {
      debugPrint('Could not schedule reminders: $e');
    }
  }
}
