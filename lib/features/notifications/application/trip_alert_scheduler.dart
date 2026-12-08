import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../domain/trip_alerts.dart';
import 'reminder_scheduler.dart';

/// Shows one trip's bus alerts. Swapped for a fake in tests.
abstract class TripAlertScheduler {
  /// Asks to show notifications. True if allowed.
  Future<bool> requestPermission();

  /// Replaces any earlier trip's alerts with [alerts].
  Future<void> replace(List<TripAlert> alerts);
}

final tripAlertSchedulerProvider = Provider<TripAlertScheduler>(
  (ref) => LocalTripAlertScheduler(ref.watch(reminderSchedulerProvider)),
);

/// [TripAlertScheduler] on the phone's notifications. Uses exact-enough
/// inexact alarms (a few minutes late is fine with a 30 to 90 minute lead),
/// so no exact-alarm permission is needed.
class LocalTripAlertScheduler implements TripAlertScheduler {
  LocalTripAlertScheduler(this._reminders);

  /// Shares the permission request with the repeating reminders.
  final ReminderScheduler _reminders;
  final _plugin = FlutterLocalNotificationsPlugin();
  Future<bool>? _ready;

  static const _channel = AndroidNotificationDetails(
    'tabi_trip_alerts',
    'Bus alerts',
    channelDescription: 'Before the buses on your trip leave.',
    importance: Importance.high,
    priority: Priority.high,
  );

  static bool get _supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  Future<bool> _init() => _ready ??= () async {
    if (!_supported) return false;
    tzdata.initializeTimeZones();
    tz.setLocalLocation(localLocation(DateTime.now().timeZoneOffset));
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
    );
    return true;
  }();

  @override
  Future<bool> requestPermission() => _reminders.requestPermission();

  @override
  Future<void> replace(List<TripAlert> alerts) async {
    if (!await _init()) return;
    for (final id in tripAlertIds) {
      await _plugin.cancel(id: id);
    }
    for (final alert in alerts) {
      await _plugin.zonedSchedule(
        id: alert.id,
        title: alert.title,
        body: alert.body,
        scheduledDate: tz.TZDateTime.from(alert.at, tz.local),
        notificationDetails: const NotificationDetails(
          android: _channel,
          iOS: DarwinNotificationDetails(),
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
    }
  }
}
