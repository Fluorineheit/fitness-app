import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/db/app_database.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/ui/note_editor.dart';
import '../../analytics/providers.dart';
import '../../exercises/ui/exercise_detail_screen.dart';
import '../../exercises/ui/exercise_list_screen.dart';
import '../../exercises/ui/exercise_thumb.dart';
import '../data/workout_repository.dart';
import '../../readiness/ui/check_in.dart';
import '../../routines/providers.dart';
import '../domain/progression.dart';
import '../domain/set_rules.dart';
import '../../../core/platform/platform_providers.dart';
import '../../../core/platform/platform_services.dart';
import '../providers.dart';
import '../rest_controller.dart';
import 'rest_screen.dart';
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
      AsyncData(value: final v?) => _KeepAwake(
        child: Scaffold(
          appBar: AppBar(
            title: _Elapsed(
              label: v.routineName ?? 'Workout',
              startedAt: v.workout.startedAt,
            ),
            actions: [
              PopupMenuButton<void>(
                itemBuilder: (_) => [
                  PopupMenuItem(
                    onTap: () =>
                        ref.read(collapsedExercisesProvider.notifier).setAll([
                          for (final e in v.exercises) e.entry.id,
                        ], collapsed: true),
                    child: const Text('Collapse all'),
                  ),
                  PopupMenuItem(
                    onTap: () =>
                        ref.read(collapsedExercisesProvider.notifier).setAll([
                          for (final e in v.exercises) e.entry.id,
                        ], collapsed: false),
                    child: const Text('Expand all'),
                  ),
                  PopupMenuItem(
                    onTap: () => _editWorkoutNote(context, ref, v),
                    child: Text(
                      v.workout.note == null
                          ? 'Add workout note'
                          : 'Edit workout note',
                    ),
                  ),
                  const PopupMenuDivider(),
                  PopupMenuItem(
                    onTap: () => _discard(context, ref),
                    child: const Text('Discard workout'),
                  ),
                ],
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
              CheckInCard(workout: v.workout, doneSets: v.doneSets),
              if (v.workout.note case final note?) ...[
                Card(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                    child: NoteLine(
                      text: note,
                      onTap: () => _editWorkoutNote(context, ref, v),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],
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
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  RestBar(workoutId: workoutId),
                  const SizedBox(height: 8),
                  FilledButton(
                    onPressed: () => _finish(context, ref, v),
                    child: const Text('Finish workout'),
                  ),
                ],
              ),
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

  Future<void> _editWorkoutNote(
    BuildContext context,
    WidgetRef ref,
    WorkoutView v,
  ) async {
    final repo = ref.read(workoutRepositoryProvider);
    final text = await showNoteEditor(
      context,
      title: 'Workout note',
      initial: v.workout.note ?? '',
      hint: 'How it went: sleep, energy, anything that hurt',
    );
    if (text != null) await repo.setWorkoutNote(workoutId, text);
  }

  Future<void> _finish(
    BuildContext context,
    WidgetRef ref,
    WorkoutView v,
  ) async {
    if (v.doneSets == 0) return _discard(context, ref, empty: true);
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
    // A rest still running counts up to now.
    await ref.read(restControllerProvider.notifier).skip();
    await ref.read(workoutRepositoryProvider).finish(workoutId);
    if (!context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    Navigator.of(context).pop();
    messenger.showSnackBar(
      SnackBar(content: Text('Workout saved · ${v.doneSets} sets')),
    );
  }

  Future<void> _discard(
    BuildContext context,
    WidgetRef ref, {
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
    await ref.read(restControllerProvider.notifier).cancel();
    await ref.read(workoutRepositoryProvider).discard(workoutId);
    if (context.mounted) Navigator.of(context).pop();
  }
}

/// Keeps the screen on while the workout screen is open.
class _KeepAwake extends ConsumerStatefulWidget {
  const _KeepAwake({required this.child});

  final Widget child;

  @override
  ConsumerState<_KeepAwake> createState() => _KeepAwakeState();
}

class _KeepAwakeState extends ConsumerState<_KeepAwake> {
  late final WakeLock _lock = ref.read(wakeLockProvider);

  @override
  void initState() {
    super.initState();
    _lock.enable();
  }

  @override
  void dispose() {
    _lock.disable();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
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
    final prs = ref.watch(prsProvider);
    final current = item.current;
    final last = [for (final s in item.lastSets) s.values];

    final collapsed = ref
        .watch(collapsedExercisesProvider)
        .contains(item.entry.id);
    final done = item.sets.where((s) => s.isDone).toList();
    final allDone = item.sets.isNotEmpty && done.length == item.sets.length;
    final doneWorking = [
      for (final s in done)
        if (s.kind == SetKind.working) s.values,
    ];

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header: tap anywhere on it to collapse or expand the card.
          InkWell(
            onTap: () => ref
                .read(collapsedExercisesProvider.notifier)
                .toggle(item.entry.id),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: AppTheme.tapTarget),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
                child: Row(
                  children: [
                    AnimatedRotation(
                      turns: collapsed ? -0.25 : 0,
                      duration: const Duration(milliseconds: 200),
                      child: Icon(
                        Icons.expand_more,
                        semanticLabel: collapsed ? 'Expand' : 'Collapse',
                      ),
                    ),
                    const SizedBox(width: 8),
                    ExerciseThumb(exercise: item.exercise, size: 40),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.exercise.name,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          if (collapsed)
                            Text(
                              [
                                allDone
                                    ? 'All ${item.sets.length} sets done'
                                    : '${done.length} of ${item.sets.length} '
                                          'sets done',
                                if (doneWorking.isNotEmpty)
                                  SetFormat.summary(item.type, doneWorking),
                              ].join(' · '),
                              style: TextStyle(color: muted),
                            ),
                        ],
                      ),
                    ),
                    if (allDone)
                      const Padding(
                        padding: EdgeInsets.only(left: 8),
                        child: Icon(
                          Icons.check_circle,
                          color: AppColors.success,
                          size: 20,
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
                          onTap: () => editExerciseNote(context, repo, item),
                          child: Text(
                            item.entry.note == null ? 'Add note' : 'Edit note',
                          ),
                        ),
                        if (done.isEmpty)
                          PopupMenuItem(
                            onTap: () => _swap(context, ref, repo),
                            child: const Text('Swap for this workout'),
                          ),
                        PopupMenuItem(
                          onTap: () => _remove(context, repo),
                          child: const Text('Remove exercise'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOut,
            alignment: Alignment.topCenter,
            child: collapsed
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 8, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (item.target case final target?)
                          Padding(
                            padding: const EdgeInsets.only(right: 8, bottom: 2),
                            child: Text(
                              'Target: ${target.format(item.type)} per set',
                              style: TextStyle(color: muted),
                            ),
                          ),
                        if (item.target case final target?)
                          if (SuggestionText.of(
                                item.suggestion,
                                type: item.type,
                                target: target,
                                step: item.loadStep,
                                nextName: item.nextVariation?.name,
                              )
                              case final text?)
                            _SuggestionLine(
                              kind: item.suggestion.kind,
                              text: text,
                              onMoveUp:
                                  item.nextVariation != null && done.isEmpty
                                  ? () => _moveUp(context, ref, repo)
                                  : null,
                            ),
                        if (last.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(right: 8, bottom: 4),
                            child: Text(
                              'Last: ${SetFormat.summary(item.type, last)}',
                              style: TextStyle(color: muted),
                            ),
                          ),
                        if (item.lastNote case final note?)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: NoteLine(
                              text: note,
                              label: 'Last time',
                              muted: true,
                            ),
                          ),
                        if (item.entry.note case final note?)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: NoteLine(
                              text: note,
                              onTap: () =>
                                  editExerciseNote(context, repo, item),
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
                                    workoutId: workoutId,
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
                                    prs: prs[s.id] ?? const {},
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
                              onPressed: () =>
                                  repo.addSet(item.entry.id, SetKind.working),
                              icon: const Icon(Icons.add),
                              label: const Text('Set'),
                            ),
                            TextButton.icon(
                              onPressed: () =>
                                  repo.addSet(item.entry.id, SetKind.warmup),
                              icon: const Icon(Icons.add),
                              label: const Text('Warm-up'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  /// The same working set last session, for the hint above the steppers.
  static SetValues? _lastFor(WorkoutSet s, String label, List<SetValues> last) {
    final n = int.tryParse(label);
    if (s.kind != SetKind.working || n == null || n > last.length) return null;
    return last[n - 1];
  }

  /// Another exercise in this place for this workout only; the routine
  /// keeps the original.
  Future<void> _swap(
    BuildContext context,
    WidgetRef ref,
    WorkoutRepository repo,
  ) async {
    final view = ref.read(workoutProvider(workoutId)).value;
    final picked = await pickExercise(
      context,
      exclude: {
        for (final e in view?.exercises ?? const <WorkoutExerciseView>[])
          e.exercise.id,
      },
    );
    if (picked != null) await repo.swapExercise(item.entry.id, picked.id);
  }

  /// Swaps in the next harder variation: for this workout, or from now on
  /// in the routine too.
  Future<void> _moveUp(
    BuildContext context,
    WidgetRef ref,
    WorkoutRepository repo,
  ) async {
    final next = item.nextVariation;
    if (next == null) return;
    final view = ref.read(workoutProvider(workoutId)).value;
    final routineId = view?.workout.routineId;
    final routineName = view?.routineName;
    final inRoutine = routineId != null && routineName != null;
    final fromNowOn = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text('Move up to ${next.name}?'),
        content: Text(
          inRoutine
              ? 'It takes the place of ${item.exercise.name} with the same '
                    'sets and target. "From now on" also changes $routineName.'
              : 'It takes the place of ${item.exercise.name} for this '
                    'workout, with the same sets and target.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(false),
            child: const Text('This workout'),
          ),
          if (inRoutine)
            TextButton(
              onPressed: () => Navigator.of(dialog).pop(true),
              child: const Text('From now on'),
            ),
        ],
      ),
    );
    if (fromNowOn == null) return;
    if (fromNowOn && routineId != null) {
      await ref
          .read(routineRepositoryProvider)
          .replaceExercise(routineId, item.exercise.id, next.id);
    }
    await repo.swapExercise(item.entry.id, next.id);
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
    required this.workoutId,
    required this.item,
    required this.set,
    required this.label,
    required this.lastSame,
  });

  final String workoutId;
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
            onPressed: () => completeSetAndRest(
              context,
              ref,
              workoutId: workoutId,
              item: item,
              set: set,
            ),
            icon: const Icon(Icons.check),
            label: const Text('Done'),
          ),
        ],
      ),
    );
  }
}

/// "Push A · 12:34" ("Workout · …" without a routine), updated every second.
class _Elapsed extends StatefulWidget {
  const _Elapsed({required this.label, required this.startedAt});

  final String label;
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
      '${widget.label} · '
      '${SetFormat.duration(elapsed.isNegative ? Duration.zero : elapsed)}',
      style: AppTheme.numbers,
    );
  }
}

/// What the progression engine suggests for this exercise today: green to
/// move up, amber to hold back or deload, grey to repeat.
class _SuggestionLine extends StatelessWidget {
  const _SuggestionLine({
    required this.kind,
    required this.text,
    this.onMoveUp,
  });

  final SuggestionKind kind;
  final String text;

  /// Shown as "Swap" for a next variation while nothing is done yet.
  final VoidCallback? onMoveUp;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final (icon, color) = switch (kind) {
      SuggestionKind.addLoad ||
      SuggestionKind.nextVariation => (Icons.trending_up, AppColors.success),
      SuggestionKind.deload => (Icons.trending_down, AppColors.warning),
      SuggestionKind.capped => (Icons.pause_circle_outline, AppColors.warning),
      SuggestionKind.repeat ||
      SuggestionKind.none => (Icons.trending_flat, muted),
    };
    return Padding(
      padding: const EdgeInsets.only(right: 8, bottom: 4),
      child: Row(
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 6),
          Expanded(
            child: Text(text, style: TextStyle(color: color)),
          ),
          if (onMoveUp != null)
            TextButton(onPressed: onMoveUp, child: const Text('Swap')),
        ],
      ),
    );
  }
}

/// Edits the note on [item] in its workout (also used from History).
Future<void> editExerciseNote(
  BuildContext context,
  WorkoutRepository repo,
  WorkoutExerciseView item,
) async {
  final text = await showNoteEditor(
    context,
    title: 'Note on ${item.exercise.name}',
    initial: item.entry.note ?? '',
    hint: 'Shown next time, e.g. "left shoulder pinched at the bottom"',
  );
  if (text != null) await repo.setExerciseNote(item.entry.id, text);
}
