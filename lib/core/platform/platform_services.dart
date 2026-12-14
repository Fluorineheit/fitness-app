import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'package:wakelock_plus/wakelock_plus.dart';

// Android-only capabilities behind small interfaces (DESIGN.md ›
// Architecture). Each has an Android implementation and a desktop stand-in
// that does nothing; `platform_providers.dart` picks one at startup.

/// Tells the user about a running rest outside the app: a lock-screen
/// countdown while resting, and an alert when it is over, even if the app
/// was closed in the meantime.
abstract interface class RestAlert {
  /// Asks for the notification permission (Android 13+). True if granted.
  Future<bool> requestPermission();

  /// Shows (or updates) the countdown and schedules the end alert.
  Future<void> show({
    required DateTime endsAt,
    required String title,
    required String body,
  });

  /// Removes the countdown and the pending end alert.
  Future<void> cancel();
}

/// Training-day reminders scheduled on the phone.
abstract interface class TrainingReminders {
  /// Asks for the notification permission (Android 13+). True if granted.
  Future<bool> requestPermission();

  /// Replaces every scheduled reminder with one at each of [times] (local).
  Future<void> replaceAll(
    List<DateTime> times, {
    required String title,
    required String body,
  });

  /// Shows a reminder right now, to check how it looks and sounds.
  Future<void> showNow({required String title, required String body});
}

abstract interface class Haptics {
  /// A short tick, e.g. on Done.
  void tap();
}

/// Keeps the screen on during a workout.
abstract interface class WakeLock {
  Future<void> enable();
  Future<void> disable();
}

/// Some phones (Samsung especially) kill background apps; an exemption keeps
/// the rest alert reliable.
abstract interface class BatteryOptimizationPrompt {
  Future<bool> isExempt();

  /// Shows the system dialog. True if the app is exempt afterwards.
  Future<bool> request();
}

// ---- Android ---------------------------------------------------------------

/// Android fixes a channel's vibration once it exists, so a new pattern
/// needs a new channel id; these old ids are deleted at start-up.
const _oldChannels = ['rest_over'];

Future<AndroidFlutterLocalNotificationsPlugin?>? _notificationsReady;

/// The notifications plugin, set up once for the rest alert and reminders.
Future<AndroidFlutterLocalNotificationsPlugin?> _notifications() =>
    _notificationsReady ??= () async {
      tzdata.initializeTimeZones();
      final android = FlutterLocalNotificationsPlugin()
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      await android?.initialize(
        settings: const AndroidInitializationSettings('@mipmap/ic_launcher'),
      );
      for (final id in _oldChannels) {
        await android?.deleteNotificationChannel(channelId: id);
      }
      return android;
    }();

Future<AndroidScheduleMode> _scheduleMode(
  AndroidFlutterLocalNotificationsPlugin android,
) async => await android.canScheduleExactNotifications() ?? false
    ? AndroidScheduleMode.exactAllowWhileIdle
    : AndroidScheduleMode.inexactAllowWhileIdle;

class AndroidRestAlert implements RestAlert {
  static const _countdownId = 1;
  static const _overId = 2;
  static const _overChannel = 'rest_over_2buzz';

  /// Two medium buzzes: wait 0, buzz 400 ms, pause 250 ms, buzz 400 ms.
  static final _overVibration = Int64List.fromList([0, 400, 250, 400]);

  Future<AndroidFlutterLocalNotificationsPlugin?> get _android =>
      _notifications();

  @override
  Future<bool> requestPermission() async =>
      await (await _android)?.requestNotificationsPermission() ?? false;

  @override
  Future<void> show({
    required DateTime endsAt,
    required String title,
    required String body,
  }) async {
    final android = await _android;
    if (android == null) return;
    await android.cancel(id: _overId);

    await android.show(
      id: _countdownId,
      title: title,
      body: body,
      notificationDetails: AndroidNotificationDetails(
        'rest_countdown',
        'Rest countdown',
        channelDescription: 'Time left in the current rest',
        importance: Importance.low,
        priority: Priority.low,
        ongoing: true,
        onlyAlertOnce: true,
        silent: true,
        visibility: NotificationVisibility.public,
        category: AndroidNotificationCategory.stopwatch,
        when: endsAt.millisecondsSinceEpoch,
        usesChronometer: true,
        chronometerCountDown: true,
        timeoutAfter: endsAt
            .difference(DateTime.now())
            .inMilliseconds
            .clamp(1000, 1 << 30),
      ),
    );

    final end = tz.TZDateTime.from(endsAt, tz.UTC);
    if (!end.isAfter(tz.TZDateTime.now(tz.UTC))) return;
    await android.zonedSchedule(
      id: _overId,
      title: 'Rest over',
      body: body,
      scheduledDate: end,
      scheduleMode: await _scheduleMode(android),
      notificationDetails: AndroidNotificationDetails(
        _overChannel,
        'Rest over',
        channelDescription: 'Alert when the rest timer ends',
        importance: Importance.high,
        priority: Priority.high,
        enableVibration: true,
        vibrationPattern: _overVibration,
        visibility: NotificationVisibility.public,
        category: AndroidNotificationCategory.alarm,
        timeoutAfter: 60000,
      ),
    );
  }

  @override
  Future<void> cancel() async {
    final android = await _android;
    await android?.cancel(id: _countdownId);
    await android?.cancel(id: _overId);
  }
}

class AndroidTrainingReminders implements TrainingReminders {
  /// Reminder ids: one per day of the scheduling horizon.
  static const _firstId = 1000;
  static const _maxReminders = 60;
  static const _testId = 999;

  static const _details = AndroidNotificationDetails(
    'training_reminder',
    'Training reminders',
    channelDescription: 'On your training days, which routine is next',
    importance: Importance.defaultImportance,
    priority: Priority.defaultPriority,
    category: AndroidNotificationCategory.reminder,
  );

  @override
  Future<void> showNow({required String title, required String body}) async {
    await (await _notifications())?.show(
      id: _testId,
      title: title,
      body: body,
      notificationDetails: _details,
    );
  }

  @override
  Future<bool> requestPermission() async =>
      await (await _notifications())?.requestNotificationsPermission() ?? false;

  @override
  Future<void> replaceAll(
    List<DateTime> times, {
    required String title,
    required String body,
  }) async {
    final android = await _notifications();
    if (android == null) return;
    for (var i = 0; i < _maxReminders; i++) {
      await android.cancel(id: _firstId + i);
    }
    if (times.isEmpty) return;
    final mode = await _scheduleMode(android);
    for (final (i, at) in times.take(_maxReminders).indexed) {
      await android.zonedSchedule(
        id: _firstId + i,
        title: title,
        body: body,
        // Local wall-clock time turned into an instant; the device keeps
        // daylight-saving changes right because each date is computed alone.
        scheduledDate: tz.TZDateTime.from(at.toUtc(), tz.UTC),
        scheduleMode: mode,
        notificationDetails: _details,
      );
    }
  }
}

class AndroidHaptics implements Haptics {
  @override
  void tap() => HapticFeedback.mediumImpact();
}

class PluginWakeLock implements WakeLock {
  @override
  Future<void> enable() => WakelockPlus.enable();

  @override
  Future<void> disable() => WakelockPlus.disable();
}

class AndroidBatteryOptimizationPrompt implements BatteryOptimizationPrompt {
  @override
  Future<bool> isExempt() => Permission.ignoreBatteryOptimizations.isGranted;

  @override
  Future<bool> request() async =>
      (await Permission.ignoreBatteryOptimizations.request()).isGranted;
}

// ---- desktop stand-ins -----------------------------------------------------

class NoRestAlert implements RestAlert {
  const NoRestAlert();

  @override
  Future<bool> requestPermission() async => true;

  @override
  Future<void> show({
    required DateTime endsAt,
    required String title,
    required String body,
  }) async {}

  @override
  Future<void> cancel() async {}
}

class NoTrainingReminders implements TrainingReminders {
  const NoTrainingReminders();

  @override
  Future<bool> requestPermission() async => true;

  @override
  Future<void> replaceAll(
    List<DateTime> times, {
    required String title,
    required String body,
  }) async {}

  @override
  Future<void> showNow({required String title, required String body}) async {}
}

class NoHaptics implements Haptics {
  const NoHaptics();

  @override
  void tap() {}
}

class NoWakeLock implements WakeLock {
  const NoWakeLock();

  @override
  Future<void> enable() async {}

  @override
  Future<void> disable() async {}
}

class NoBatteryOptimizationPrompt implements BatteryOptimizationPrompt {
  const NoBatteryOptimizationPrompt();

  @override
  Future<bool> isExempt() async => true;

  @override
  Future<bool> request() async => true;
}
