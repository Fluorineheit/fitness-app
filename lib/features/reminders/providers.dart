import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/database_provider.dart';
import '../../core/platform/platform_providers.dart';
import '../routines/providers.dart';
import '../workout/providers.dart';
import 'data/reminder_store.dart';
import 'domain/reminder_rules.dart';

final reminderStoreProvider = Provider(
  (ref) => ReminderStore(ref.watch(databaseProvider)),
);

final reminderSettingsProvider = StreamProvider<ReminderSettings>(
  (ref) => ref.watch(reminderStoreProvider).watch(),
);

/// Keeps the reminders scheduled on the phone in step with the settings,
/// the routine that is next, and whether you trained today. Re-runs when
/// any of those change; the app shell keeps it alive.
final reminderSyncProvider = FutureProvider.autoDispose<void>((ref) async {
  final settings = await ref.watch(reminderSettingsProvider.future);
  final rotation = await ref.watch(rotationProvider.future);
  final active = await ref.watch(activeWorkoutProvider.future);
  final now = ref.read(clockProvider)().toLocal();

  final lastFinished = await ref
      .read(workoutRepositoryProvider)
      .lastFinishedStart();
  final last = lastFinished?.toLocal();
  final trainedToday =
      active != null ||
      (last != null &&
          last.year == now.year &&
          last.month == now.month &&
          last.day == now.day);

  final message = ReminderPlan.message(rotation?.next.routine.name);
  await ref
      .read(trainingRemindersProvider)
      .replaceAll(
        ReminderPlan.occurrences(settings, now, trainedToday: trainedToday),
        title: message.title,
        body: message.body,
      );
});
