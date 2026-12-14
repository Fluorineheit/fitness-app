import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'platform_services.dart';

/// True on the phone; false on the Windows development build and in tests,
/// which then get the do-nothing stand-ins.
final isAndroidProvider = Provider<bool>((ref) => Platform.isAndroid);

final restAlertProvider = Provider<RestAlert>(
  (ref) =>
      ref.watch(isAndroidProvider) ? AndroidRestAlert() : const NoRestAlert(),
);

final trainingRemindersProvider = Provider<TrainingReminders>(
  (ref) => ref.watch(isAndroidProvider)
      ? AndroidTrainingReminders()
      : const NoTrainingReminders(),
);

final hapticsProvider = Provider<Haptics>(
  (ref) => ref.watch(isAndroidProvider) ? AndroidHaptics() : const NoHaptics(),
);

final wakeLockProvider = Provider<WakeLock>(
  (ref) => ref.watch(isAndroidProvider) ? PluginWakeLock() : const NoWakeLock(),
);

final batteryOptimizationProvider = Provider<BatteryOptimizationPrompt>(
  (ref) => ref.watch(isAndroidProvider)
      ? AndroidBatteryOptimizationPrompt()
      : const NoBatteryOptimizationPrompt(),
);

/// Injected so the rest timer can be tested with a fixed time.
final clockProvider = Provider<DateTime Function()>(
  (ref) =>
      () => DateTime.now().toUtc(),
);
