import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/db/app_database.dart';
import '../providers.dart';
import 'rest_screen.dart';
import 'set_widgets.dart';
import 'workout_screen.dart';

/// Home tab: start or resume a workout. Routines and the rotation arrive in
/// M2.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final active = ref.watch(activeWorkoutProvider);
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;

    return Scaffold(
      appBar: AppBar(title: const Text('Repforge')),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          8,
          16,
          24 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          switch (active) {
            AsyncData(value: final w?) => _ResumeCard(workout: w),
            AsyncData() => _StartCard(),
            AsyncError(:final error) => Text('Could not load: $error'),
            _ => const SizedBox(height: 120),
          },
          const SizedBox(height: 12),
          Card(
            child: ListTile(
              leading: const Icon(Icons.event_repeat),
              title: const Text('Routines'),
              subtitle: Text(
                'Plans and the rotation arrive in M2',
                style: TextStyle(color: muted),
              ),
            ),
          ),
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
            onPressed: () async {
              // Starting swaps this card for the Resume card, so take what
              // is needed from context and ref before that happens.
              final navigator = Navigator.of(context);
              final repo = ref.read(workoutRepositoryProvider);
              await maybeAskRestSetup(context, ref);
              final id = await repo.start();
              if (navigator.mounted) {
                navigator.push(
                  MaterialPageRoute<void>(
                    builder: (_) => WorkoutScreen(workoutId: id),
                  ),
                );
              }
            },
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
              'Workout in progress',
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
