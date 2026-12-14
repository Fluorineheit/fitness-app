import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../exercises/domain/exercise_classification.dart';
import '../../exercises/ui/exercise_list_screen.dart';
import '../../exercises/ui/exercise_thumb.dart';
import '../../workout/domain/set_rules.dart';
import '../../workout/ui/set_widgets.dart';
import '../data/routine_repository.dart';
import '../providers.dart';
import 'routines_screen.dart';

/// One routine: its exercises in order, each with sets and a rep range.
class RoutineEditorScreen extends ConsumerWidget {
  const RoutineEditorScreen({super.key, required this.routineId});

  final String routineId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final view = ref.watch(routineProvider(routineId)).value;
    final repo = ref.read(routineRepositoryProvider);
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    if (view == null) {
      return Scaffold(appBar: AppBar());
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(view.routine.name),
        actions: [
          IconButton(
            tooltip: 'Rename',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () async {
              final name = await askRoutineName(
                context,
                title: 'Rename routine',
                initial: view.routine.name,
              );
              if (name != null) await repo.rename(routineId, name);
            },
          ),
          PopupMenuButton<void>(
            itemBuilder: (_) => [
              PopupMenuItem(
                onTap: () => _delete(context, repo, view),
                child: const Text('Delete routine'),
              ),
            ],
          ),
        ],
      ),
      body: view.items.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text(
                  'No exercises yet.\nAdd the ones you do in this workout.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: muted),
                ),
              ),
            )
          : ReorderableListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              buildDefaultDragHandles: false,
              itemCount: view.items.length,
              onReorderItem: (from, to) {
                final ids = [for (final i in view.items) i.entry.id];
                final moved = ids.removeAt(from);
                ids.insert(to, moved);
                repo.reorderExercises(ids);
              },
              itemBuilder: (context, i) {
                final item = view.items[i];
                return Card(
                  key: ValueKey(item.entry.id),
                  child: ListTile(
                    minTileHeight: 72,
                    leading: ExerciseThumb(exercise: item.exercise),
                    title: Text(item.exercise.name),
                    subtitle: Text(item.summary),
                    trailing: ReorderableDragStartListener(
                      index: i,
                      child: const Padding(
                        padding: EdgeInsets.all(12),
                        child: Icon(Icons.drag_handle),
                      ),
                    ),
                    onTap: () => _showItemSheet(context, routineId, item),
                  ),
                );
              },
            ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton.icon(
            onPressed: () async {
              final picked = await pickExercise(
                context,
                exclude: {for (final i in view.items) i.exercise.id},
              );
              if (picked != null) await repo.addExercise(routineId, picked.id);
            },
            icon: const Icon(Icons.add),
            label: const Text('Add exercise'),
          ),
        ),
      ),
    );
  }

  Future<void> _delete(
    BuildContext context,
    RoutineRepository repo,
    RoutineView view,
  ) async {
    final navigator = Navigator.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text('Delete ${view.routine.name}?'),
        content: const Text(
          'It leaves the rotation. Workouts you already did stay in History.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(true),
            style: TextButton.styleFrom(foregroundColor: AppColors.danger),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await repo.delete(view.routine.id);
    if (navigator.mounted) navigator.pop();
  }
}

/// Sets, rep range and warm-ups of one exercise; changes save right away.
Future<void> _showItemSheet(
  BuildContext context,
  String routineId,
  RoutineItem start,
) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (sheet) => Consumer(
    builder: (context, ref, _) {
      final view = ref.watch(routineProvider(routineId)).value;
      final item =
          view?.items.where((i) => i.entry.id == start.entry.id).firstOrNull ??
          start;
      final repo = ref.read(routineRepositoryProvider);
      final type = item.type;
      final range = item.range;
      final step = TargetRange.step(type);
      final unit = type == TrackingType.hold ? 'seconds' : 'reps';
      final muted = Theme.of(context).colorScheme.onSurfaceVariant;

      void setRange(TargetRange r) => repo.updateItem(item.entry.id, range: r);
      Future<void> typeRange({required bool low}) async {
        final v = await askNumber(
          context,
          title: low ? 'Lowest $unit' : 'Highest $unit',
          initial: '${low ? range.min : range.max}',
        );
        if (v == null) return;
        final delta = v.round() - (low ? range.min : range.max);
        setRange(
          low
              ? range.adjust(type, minDelta: delta)
              : range.adjust(type, maxDelta: delta),
        );
      }

      Future<void> typeCount({required bool warmup}) async {
        final v = await askNumber(
          context,
          title: warmup ? 'Warm-up sets' : 'Working sets',
          initial: '${warmup ? item.entry.warmupSets : item.entry.workingSets}',
        );
        if (v == null) return;
        await repo.updateItem(
          item.entry.id,
          warmupSets: warmup ? v.round() : null,
          workingSets: warmup ? null : v.round(),
        );
      }

      Widget label(String text) => Padding(
        padding: const EdgeInsets.only(top: 16, bottom: 4),
        child: Text(text, style: TextStyle(color: muted)),
      );

      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                item.exercise.name,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              Text(item.summary, style: TextStyle(color: muted)),
              label('Working sets'),
              ValueStepper(
                value: '${item.entry.workingSets}',
                unit: 'sets',
                onMinus: () => repo.updateItem(
                  item.entry.id,
                  workingSets: item.entry.workingSets - 1,
                ),
                onPlus: () => repo.updateItem(
                  item.entry.id,
                  workingSets: item.entry.workingSets + 1,
                ),
                onEdit: () => typeCount(warmup: false),
              ),
              label(
                type == TrackingType.hold
                    ? 'Hold time per set'
                    : 'Rep range per set (same numbers = fixed target)',
              ),
              ValueStepper(
                value: '${range.min}',
                unit: 'lowest $unit',
                onMinus: () => setRange(range.adjust(type, minDelta: -step)),
                onPlus: () => setRange(range.adjust(type, minDelta: step)),
                onEdit: () => typeRange(low: true),
              ),
              const SizedBox(height: 8),
              ValueStepper(
                value: '${range.max}',
                unit: 'highest $unit',
                onMinus: () => setRange(range.adjust(type, maxDelta: -step)),
                onPlus: () => setRange(range.adjust(type, maxDelta: step)),
                onEdit: () => typeRange(low: false),
              ),
              label('Warm-up sets'),
              ValueStepper(
                value: '${item.entry.warmupSets}',
                unit: 'warm-up sets',
                onMinus: () => repo.updateItem(
                  item.entry.id,
                  warmupSets: item.entry.warmupSets - 1,
                ),
                onPlus: () => repo.updateItem(
                  item.entry.id,
                  warmupSets: item.entry.warmupSets + 1,
                ),
                onEdit: () => typeCount(warmup: true),
              ),
              const SizedBox(height: 16),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () {
                    repo.removeExercise(item.entry.id);
                    Navigator.of(sheet).pop();
                  },
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.danger,
                  ),
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('Remove from routine'),
                ),
              ),
            ],
          ),
        ),
      );
    },
  ),
);
