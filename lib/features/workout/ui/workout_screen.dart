import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/db/app_database.dart';
import '../../../core/theme/app_theme.dart';
import '../../exercises/ui/exercise_detail_screen.dart';
import '../../exercises/ui/exercise_list_screen.dart';
import '../data/workout_repository.dart';
import '../domain/set_rules.dart';
import '../providers.dart';
import 'set_widgets.dart';

/// The workout in progress: a scrolling list of exercises. The first set not
/// done in each exercise has the steppers and the Done button.
class WorkoutScreen extends ConsumerWidget {
  const WorkoutScreen({super.key, required this.workoutId});

  final String workoutId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final view = ref.watch(workoutProvider(workoutId));
    final repo = ref.read(workoutRepositoryProvider);

    return switch (view) {
      AsyncData(value: final v?) => Scaffold(
        appBar: AppBar(
          title: _Elapsed(startedAt: v.workout.startedAt),
          actions: [
            PopupMenuButton<void>(
              itemBuilder: (_) => [
                PopupMenuItem(
                  onTap: () => _discard(context, repo),
                  child: const Text('Discard workout'),
                ),
              ],
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            for (final e in v.exercises) ...[
              _ExerciseCard(workoutId: workoutId, item: e),
              const SizedBox(height: 12),
            ],
            if (v.exercises.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 32),
                child: Text(
                  'Add your first exercise',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(AppTheme.tapTarget),
              ),
              onPressed: () async {
                final picked = await pickExercise(
                  context,
                  exclude: {for (final e in v.exercises) e.exercise.id},
                );
                if (picked != null) {
                  await repo.addExercise(workoutId, picked.id);
                }
              },
              icon: const Icon(Icons.add),
              label: const Text('Add exercise'),
            ),
          ],
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: FilledButton(
              onPressed: () => _finish(context, repo, v),
              child: const Text('Finish workout'),
            ),
          ),
        ),
      ),
      AsyncError(:final error) => Scaffold(
        appBar: AppBar(),
        body: Center(child: Text('Could not load: $error')),
      ),
      AsyncData() => Scaffold(
        appBar: AppBar(),
        body: const Center(child: Text('This workout no longer exists')),
      ),
      _ => const Scaffold(body: Center(child: CircularProgressIndicator())),
    };
  }

  Future<void> _finish(
    BuildContext context,
    WorkoutRepository repo,
    WorkoutView v,
  ) async {
    if (v.doneSets == 0) return _discard(context, repo, empty: true);
    if (v.openSets > 0) {
      final ok = await _confirm(
        context,
        title: 'Finish workout?',
        body:
            '${v.openSets} ${v.openSets == 1 ? 'set' : 'sets'} not done '
            'will be removed.',
        action: 'Finish',
      );
      if (!ok) return;
    }
    await repo.finish(workoutId);
    if (!context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    Navigator.of(context).pop();
    messenger.showSnackBar(
      SnackBar(content: Text('Workout saved · ${v.doneSets} sets')),
    );
  }

  Future<void> _discard(
    BuildContext context,
    WorkoutRepository repo, {
    bool empty = false,
  }) async {
    final ok = await _confirm(
      context,
      title: 'Discard workout?',
      body: empty
          ? 'Nothing is logged yet, so there is nothing to save.'
          : 'Everything logged in this workout is removed.',
      action: 'Discard',
    );
    if (!ok) return;
    await repo.discard(workoutId);
    if (context.mounted) Navigator.of(context).pop();
  }
}

Future<bool> _confirm(
  BuildContext context, {
  required String title,
  required String body,
  required String action,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

class _ExerciseCard extends ConsumerWidget {
  const _ExerciseCard({required this.workoutId, required this.item});

  final String workoutId;
  final WorkoutExerciseView item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.read(workoutRepositoryProvider);
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final labels = setLabels(item.sets);
    final current = item.current;
    final last = [for (final s in item.lastSets) s.values];

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    item.exercise.name,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                PopupMenuButton<void>(
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => ExerciseDetailScreen(
                            exerciseId: item.exercise.id,
                          ),
                        ),
                      ),
                      child: const Text('Form guide'),
                    ),
                    PopupMenuItem(
                      onTap: () => _remove(context, repo),
                      child: const Text('Remove exercise'),
                    ),
                  ],
                ),
              ],
            ),
            if (last.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(right: 8, bottom: 4),
                child: Text(
                  'Last: ${SetFormat.summary(item.type, last)}',
                  style: TextStyle(color: muted),
                ),
              ),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (i, s) in item.sets.indexed)
                    if (s.id == current?.id)
                      _CurrentSet(
                        item: item,
                        set: s,
                        label: labels[i],
                        lastSame: _lastFor(s, labels[i], last),
                      )
                    else
                      SetRow(
                        label: labels[i],
                        type: item.type,
                        set: s,
                        onTap: () => showSetSheet(
                          context,
                          workoutId: workoutId,
                          setId: s.id,
                        ),
                      ),
                ],
              ),
            ),
            Row(
              children: [
                TextButton.icon(
                  onPressed: () => repo.addSet(item.entry.id, SetKind.working),
                  icon: const Icon(Icons.add),
                  label: const Text('Set'),
                ),
                TextButton.icon(
                  onPressed: () => repo.addSet(item.entry.id, SetKind.warmup),
                  icon: const Icon(Icons.add),
                  label: const Text('Warm-up'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// The same working set last session, for the hint above the steppers.
  static SetValues? _lastFor(WorkoutSet s, String label, List<SetValues> last) {
    final n = int.tryParse(label);
    if (s.kind != SetKind.working || n == null || n > last.length) return null;
    return last[n - 1];
  }

  Future<void> _remove(BuildContext context, WorkoutRepository repo) async {
    final logged = item.sets.any((s) => s.isDone);
    if (logged &&
        !await _confirm(
          context,
          title: 'Remove ${item.exercise.name}?',
          body: 'Its logged sets in this workout are removed too.',
          action: 'Remove',
        )) {
      return;
    }
    await repo.removeExercise(item.entry.id);
  }
}

/// The set being worked on: steppers pre-filled, last session's value for
/// the same set, and a large Done button.
class _CurrentSet extends ConsumerWidget {
  const _CurrentSet({
    required this.item,
    required this.set,
    required this.label,
    required this.lastSame,
  });

  final WorkoutExerciseView item;
  final WorkoutSet set;
  final String label;
  final SetValues? lastSame;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.read(workoutRepositoryProvider);
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surfaceHigh,
        borderRadius: BorderRadius.circular(AppTheme.radius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              SetBadge(label: label),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  lastSame == null
                      ? (label == 'W' ? 'Warm-up' : 'Set $label')
                      : 'Last time: ${SetFormat.one(item.type, lastSame!)}',
                  style: TextStyle(color: muted),
                ),
              ),
              IconButton(
                tooltip: 'Delete set',
                onPressed: () => repo.deleteSet(set.id),
                icon: const Icon(Icons.delete_outline),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SetValuesEditor(
            type: item.type,
            values: set.values,
            loadStep: item.loadStep,
            onChanged: (v) => repo.updateSet(set.id, v),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: () => repo.completeSet(set.id),
            icon: const Icon(Icons.check),
            label: const Text('Done'),
          ),
        ],
      ),
    );
  }
}

/// "Workout · 12:34", updated every second.
class _Elapsed extends StatefulWidget {
  const _Elapsed({required this.startedAt});

  final DateTime startedAt;

  @override
  State<_Elapsed> createState() => _ElapsedState();
}

class _ElapsedState extends State<_Elapsed> {
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final elapsed = DateTime.now().toUtc().difference(widget.startedAt);
    return Text(
      'Workout · ${SetFormat.duration(elapsed.isNegative ? Duration.zero : elapsed)}',
      style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
    );
  }
}
