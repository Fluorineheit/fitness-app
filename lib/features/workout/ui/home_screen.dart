import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/db/app_database.dart';
import '../../readiness/ui/bodyweight_screen.dart';
import '../../reminders/ui/reminder_sheet.dart';
import '../../routines/data/routine_repository.dart';
import '../../routines/providers.dart';
import '../../routines/ui/routines_screen.dart';
import '../../settings/ui/settings_screen.dart';
import '../providers.dart';
import 'rest_screen.dart';
import 'set_widgets.dart';
import 'workout_screen.dart';

/// Home tab: start or resume a workout, and the way into routines.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final active = ref.watch(activeWorkoutProvider);
    final rotation = ref.watch(rotationProvider);
    final routines = ref.watch(routinesProvider).value ?? const [];
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Repforge'),
        actions: [
          IconButton(
            tooltip: 'Settings',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const SettingsScreen()),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          8,
          16,
          24 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          switch ((active, rotation)) {
            (AsyncData(value: final w?), _) => _ResumeCard(workout: w),
            (AsyncData(), AsyncData(value: final r?)) => _NextCard(rotation: r),
            (AsyncData(), AsyncData()) => _StartCard(),
            (AsyncError(:final error), _) ||
            (_, AsyncError(:final error)) => Text('Could not load: $error'),
            _ => const SizedBox(height: 120),
          },
          const SizedBox(height: 12),
          Card(
            child: ListTile(
              minTileHeight: 72,
              leading: const Icon(Icons.event_repeat),
              title: const Text('Routines'),
              subtitle: Text(
                routines.isEmpty
                    ? 'Plan your workouts and the order you do them in'
                    : '${routines.length} in rotation: '
                          '${routines.map((r) => r.routine.name).join(' → ')}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: muted),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const RoutinesScreen()),
              ),
            ),
          ),
          const SizedBox(height: 12),
          const ReminderTile(),
          const SizedBox(height: 12),
          const BodyweightTile(),
        ],
      ),
    );
  }
}

void _open(BuildContext context, String workoutId) => Navigator.of(context)
    .push(
      MaterialPageRoute<void>(
        builder: (_) => WorkoutScreen(workoutId: workoutId),
      ),
    );

/// Starts an empty workout, or one filled from [routineId], and opens it.
Future<void> _start(
  BuildContext context,
  WidgetRef ref, {
  String? routineId,
}) async {
  // Starting swaps the calling card for the Resume card, so take what is
  // needed from context and ref before that happens.
  final navigator = Navigator.of(context);
  final repo = ref.read(workoutRepositoryProvider);
  await maybeAskRestSetup(context, ref);
  final id = await repo.start(routineId: routineId);
  if (navigator.mounted) {
    navigator.push(
      MaterialPageRoute<void>(builder: (_) => WorkoutScreen(workoutId: id)),
    );
  }
}

/// The next routine in the rotation: start it, skip it, or choose another
/// routine or an empty workout from a sheet.
class _NextCard extends ConsumerWidget {
  const _NextCard({required this.rotation});

  final RotationView rotation;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final next = rotation.next;
    final then = rotation.then;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final names = next.exerciseNames;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Next', style: TextStyle(color: muted)),
            Text(
              next.routine.name,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 4),
            Text(
              names.isEmpty ? 'No exercises yet' : names.join(' · '),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: muted),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () => _start(context, ref, routineId: next.routine.id),
              icon: const Icon(Icons.play_arrow),
              label: Text('Start ${next.routine.name}'),
            ),
            const SizedBox(height: 4),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              children: [
                if (then.routine.id != next.routine.id)
                  TextButton.icon(
                    onPressed: () => ref.read(routineRepositoryProvider).skip(),
                    icon: const Icon(Icons.skip_next),
                    label: Text('Skip to ${then.routine.name}'),
                  ),
                TextButton.icon(
                  onPressed: () async {
                    final choice = await _chooseRoutine(
                      context,
                      nextId: next.routine.id,
                    );
                    if (choice != null && context.mounted) {
                      await _start(context, ref, routineId: choice.routineId);
                    }
                  },
                  icon: const Icon(Icons.list),
                  label: const Text('Choose routine…'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Every routine in rotation order, the next one marked, plus an empty
/// workout. Returns the choice (routineId null = empty), or null if
/// dismissed. Doing a routine out of order moves the rotation on from it.
Future<({String? routineId})?> _chooseRoutine(
  BuildContext context, {
  required String nextId,
}) => showModalBottomSheet<({String? routineId})>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (sheet) => Consumer(
    builder: (context, ref, _) {
      final routines = ref.watch(routinesProvider).value ?? const [];
      final colors = Theme.of(context).colorScheme;
      return ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.8,
        ),
        child: ListView(
          shrinkWrap: true,
          padding: EdgeInsets.fromLTRB(
            8,
            0,
            8,
            16 + MediaQuery.paddingOf(context).bottom,
          ),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
              child: Text(
                'Choose routine',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                'The rotation carries on from the one you do.',
                style: TextStyle(color: colors.onSurfaceVariant),
              ),
            ),
            for (final (i, r) in routines.indexed)
              ListTile(
                minTileHeight: 72,
                leading: CircleAvatar(child: Text('${i + 1}')),
                title: Row(
                  children: [
                    Flexible(child: Text(r.routine.name)),
                    if (r.routine.id == nextId) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: colors.primaryContainer,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          'Next',
                          style: TextStyle(
                            fontSize: 12,
                            color: colors.onPrimaryContainer,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                subtitle: Text(
                  r.exerciseNames.isEmpty
                      ? 'No exercises yet'
                      : r.exerciseNames.join(' · '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                onTap: () => Navigator.of(sheet).pop((routineId: r.routine.id)),
              ),
            const Divider(),
            ListTile(
              minTileHeight: 64,
              leading: const CircleAvatar(child: Icon(Icons.add)),
              title: const Text('Empty workout'),
              subtitle: const Text('Add exercises as you go'),
              onTap: () => Navigator.of(sheet).pop((routineId: null)),
            ),
          ],
        ),
      );
    },
  ),
);

class _StartCard extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Ready to train?',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 4),
          Text(
            'Start empty and add exercises as you go.',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: () => _start(context, ref),
            icon: const Icon(Icons.play_arrow),
            label: const Text('Start empty workout'),
          ),
        ],
      ),
    ),
  );
}

class _ResumeCard extends ConsumerWidget {
  const _ResumeCard({required this.workout});

  final Workout workout;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final view = ref.watch(workoutProvider(workout.id)).value;
    final started = workout.startedAt.toLocal();
    final exercises = view?.exercises.length ?? 0;
    final done = view?.doneSets ?? 0;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              view?.routineName == null
                  ? 'Workout in progress'
                  : '${view!.routineName} in progress',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 4),
            Text(
              'Started ${formatClock(started)} · '
              '$exercises ${exercises == 1 ? 'exercise' : 'exercises'} · '
              '$done ${done == 1 ? 'set' : 'sets'} done',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () => _open(context, workout.id),
              icon: const Icon(Icons.play_arrow),
              label: const Text('Resume workout'),
            ),
          ],
        ),
      ),
    );
  }
}
