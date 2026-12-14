import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/platform/platform_providers.dart';
import '../../../core/theme/app_theme.dart';
// Used by the test-reminder button below once it moves to Settings → Debug.
// import '../../routines/providers.dart';
import '../domain/reminder_rules.dart';
import '../providers.dart';

/// Home row: what the reminders are set to; tap to change them.
class ReminderTile extends ConsumerWidget {
  const ReminderTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings =
        ref.watch(reminderSettingsProvider).value ?? const ReminderSettings();
    return Card(
      child: ListTile(
        minTileHeight: 72,
        leading: Icon(
          settings.isOn
              ? Icons.notifications_active_outlined
              : Icons.notifications_off_outlined,
        ),
        title: const Text('Reminders'),
        subtitle: Text(
          settings.isOn ? settings.describe() : 'Off · pick your training days',
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => showReminderSheet(context),
      ),
    );
  }
}

/// Training days and the time; changes save right away.
Future<void> showReminderSheet(
  BuildContext context,
) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) => Consumer(
    builder: (context, ref, _) {
      final settings =
          ref.watch(reminderSettingsProvider).value ?? const ReminderSettings();
      final store = ref.read(reminderStoreProvider);
      final muted = Theme.of(context).colorScheme.onSurfaceVariant;

      Future<void> toggle(int weekday) async {
        final updated = settings.toggleDay(weekday);
        // Turning reminders on is the moment to ask for notifications.
        if (!settings.isOn && updated.isOn) {
          await ref.read(trainingRemindersProvider).requestPermission();
        }
        await store.save(updated);
      }

      Future<void> pickTime() async {
        final picked = await showTimePicker(
          context: context,
          initialTime: TimeOfDay(hour: settings.hour, minute: settings.minute),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
            child: child!,
          ),
        );
        if (picked != null) {
          await store.save(
            settings.copyWith(hour: picked.hour, minute: picked.minute),
          );
        }
      }

      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Training reminders',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 4),
              Text(
                'A notification on your training days saying which '
                'routine is next. Skipped on a day you already trained.',
                style: TextStyle(color: muted),
              ),
              const SizedBox(height: 16),
              Text('Days', style: TextStyle(color: muted)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (var d = DateTime.monday; d <= DateTime.sunday; d++)
                    FilterChip(
                      label: Text(ReminderSettings.dayNames[d - 1]),
                      selected: settings.days.contains(d),
                      onSelected: (_) => toggle(d),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              Text('Time', style: TextStyle(color: muted)),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(AppTheme.tapTarget),
                ),
                onPressed: pickTime,
                icon: const Icon(Icons.schedule),
                label: Text(
                  settings.time,
                  style: AppTheme.numbers.copyWith(fontSize: 20),
                ),
              ),
              // Send a test reminder: hidden for now; it moves to Settings → Debug
              // later. AndroidTrainingReminders.showNow still backs it.
              // const SizedBox(height: 8),
              // TextButton.icon(
              //   onPressed: () async {
              //     final reminders = ref.read(trainingRemindersProvider);
              //     final messenger = ScaffoldMessenger.of(context);
              //     final next = ref
              //         .read(rotationProvider)
              //         .value
              //         ?.next
              //         .routine
              //         .name;
              //     await reminders.requestPermission();
              //     final message = ReminderPlan.message(next);
              //     await reminders.showNow(
              //       title: message.title,
              //       body: message.body,
              //     );
              //     messenger.showSnackBar(
              //       const SnackBar(
              //         content: Text(
              //           'Test reminder sent: check your notifications',
              //         ),
              //       ),
              //     );
              //   },
              //   icon: const Icon(Icons.notifications_outlined),
              //   label: const Text('Send a test reminder'),
              // ),
              if (settings.isOn) ...[
                TextButton(
                  onPressed: () =>
                      store.save(settings.copyWith(days: const {})),
                  child: const Text('Turn reminders off'),
                ),
              ],
            ],
          ),
        ),
      );
    },
  ),
);
