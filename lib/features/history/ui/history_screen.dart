import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/ui/note_editor.dart';
import '../../analytics/providers.dart';
import '../../readiness/ui/check_in.dart';
import '../../workout/data/workout_repository.dart';
import '../../workout/domain/set_rules.dart';
import '../../workout/providers.dart';
import '../../workout/ui/set_widgets.dart';
import '../../workout/ui/workout_screen.dart' show editExerciseNote;

/// History tab: finished workouts, newest first.
class HistoryScreen extends ConsumerWidget {
  const HistoryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(historyProvider);
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;

    return Scaffold(
      appBar: AppBar(title: const Text('History')),
      body: history.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Could not load: $e')),
        data: (items) => items.isEmpty
            ? Center(
                child: Text(
                  'Finished workouts show up here',
                  style: TextStyle(color: muted),
                ),
              )
            : ListView.separated(
                padding: EdgeInsets.fromLTRB(
                  16,
                  8,
                  16,
                  24 + MediaQuery.paddingOf(context).bottom,
                ),
                itemCount: items.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (context, i) => _HistoryTile(summary: items[i]),
              ),
      ),
    );
  }
}

class _HistoryTile extends ConsumerWidget {
  const _HistoryTile({required this.summary});

  final WorkoutSummary summary;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prs = ref.watch(prCountsProvider)[summary.workout.id] ?? 0;
    final started = summary.workout.startedAt.toLocal();
    final names = summary.exerciseNames;
    final shown = names.take(3).join(', ');
    final more = names.length > 3 ? ' +${names.length - 3} more' : '';
    final note = summary.workout.note;

    return Card(
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        minTileHeight: AppTheme.tapTarget,
        title: Text(
          [
            ?summary.routineName,
            formatDay(started),
            formatClock(started),
          ].join(' · '),
        ),
        subtitle: Text.rich(
          TextSpan(
            text:
                '${formatLength(summary.duration)} · '
                '${summary.workingSets} '
                '${summary.workingSets == 1 ? 'set' : 'sets'}'
                '${names.isEmpty ? '' : '\n$shown$more'}',
            children: [
              if (prs > 0)
                TextSpan(
                  text: '\n$prs ${prs == 1 ? 'PR' : 'PRs'}',
                  style: const TextStyle(
                    color: AppColors.success,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              if (note != null)
                TextSpan(
                  text: '\n$note',
                  style: const TextStyle(fontStyle: FontStyle.italic),
                ),
            ],
          ),
          maxLines: 5,
          overflow: TextOverflow.ellipsis,
        ),
        isThreeLine: names.isNotEmpty || note != null || prs > 0,
        trailing: const Icon(Icons.chevron_right),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => WorkoutDetailScreen(workoutId: summary.workout.id),
          ),
        ),
      ),
    );
  }
}

/// A finished workout, read-only apart from fixing a set or deleting it all.
class WorkoutDetailScreen extends ConsumerWidget {
  const WorkoutDetailScreen({super.key, required this.workoutId});

  final String workoutId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final view = ref.watch(workoutProvider(workoutId)).value;
    if (view == null) {
      return Scaffold(appBar: AppBar());
    }
    final prs = ref.watch(prsProvider);
    final w = view.workout;
    final started = w.startedAt.toLocal();
    final length = (w.finishedAt ?? w.startedAt).difference(w.startedAt);
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;

    return Scaffold(
      appBar: AppBar(
        title: Text(formatDay(started)),
        actions: [
          IconButton(
            tooltip: 'Delete workout',
            icon: const Icon(Icons.delete_outline),
            onPressed: () => _delete(context, ref),
          ),
        ],
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          0,
          16,
          24 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          Text(
            '${formatClock(started)} · ${formatLength(length)} · '
            'tap a set to fix it',
            style: TextStyle(color: muted),
          ),
          const SizedBox(height: 8),
          if (!w.readiness.isEmpty) ...[
            Card(
              child: ReadinessLine(
                readiness: w.readiness,
                onTap: () => editReadiness(context, ref, w),
              ),
            ),
            const SizedBox(height: 8),
          ],
          Card(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
              child: w.note == null
                  ? TextButton.icon(
                      onPressed: () => _editNote(context, ref, w.note),
                      icon: const Icon(Icons.sticky_note_2_outlined),
                      label: const Text('Add workout note'),
                    )
                  : NoteLine(
                      text: w.note!,
                      onTap: () => _editNote(context, ref, w.note),
                    ),
            ),
          ),
          const SizedBox(height: 12),
          for (final e in view.exercises) ...[
            Card(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            e.exercise.name,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                        if (e.entry.note == null)
                          IconButton(
                            tooltip: 'Add note on ${e.exercise.name}',
                            icon: const Icon(Icons.note_add_outlined),
                            onPressed: () => editExerciseNote(
                              context,
                              ref.read(workoutRepositoryProvider),
                              e,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    for (final (i, s) in e.sets.indexed)
                      SetRow(
                        label: setLabels(e.sets)[i],
                        type: e.type,
                        set: s,
                        prs: prs[s.id] ?? const {},
                        onTap: () => showSetSheet(
                          context,
                          workoutId: workoutId,
                          setId: s.id,
                        ),
                      ),
                    if (e.entry.note case final note?)
                      NoteLine(
                        text: note,
                        onTap: () => editExerciseNote(
                          context,
                          ref.read(workoutRepositoryProvider),
                          e,
                        ),
                      ),
                    if (e.lastSets.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          'Before: ${SetFormat.summary(e.type, [for (final s in e.lastSets) s.values])}',
                          style: TextStyle(color: muted, fontSize: 13),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
        ],
      ),
    );
  }

  Future<void> _editNote(
    BuildContext context,
    WidgetRef ref,
    String? current,
  ) async {
    final repo = ref.read(workoutRepositoryProvider);
    final text = await showNoteEditor(
      context,
      title: 'Workout note',
      initial: current ?? '',
      hint: 'How it went: sleep, energy, anything that hurt',
    );
    if (text != null) await repo.setWorkoutNote(workoutId, text);
  }

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Delete workout?'),
        content: const Text('All its sets are removed from your history.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await ref.read(workoutRepositoryProvider).discard(workoutId);
    if (context.mounted) Navigator.of(context).pop();
  }
}
