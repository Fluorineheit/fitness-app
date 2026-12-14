import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/db/app_database.dart';
import '../domain/exercise_classification.dart';
import '../providers.dart';
import 'custom_exercise_screen.dart';
import 'exercise_detail_screen.dart';
import 'exercise_thumb.dart';

/// Opens the library in pick mode and returns the chosen exercise. The
/// picker gets its own filter, so it starts clean and leaves the Exercises
/// tab's search alone. Exercises in [exclude] are shown but cannot be picked.
Future<Exercise?> pickExercise(
  BuildContext context, {
  Set<String> exclude = const {},
}) => Navigator.of(context).push<Exercise>(
  MaterialPageRoute(
    builder: (route) => ProviderScope(
      overrides: [
        exerciseFilterProvider.overrideWith(ExerciseFilterNotifier.new),
      ],
      child: ExerciseListScreen(onPick: (e) => Navigator.of(route).pop(e)),
    ),
  ),
);

/// Exercises tab: search, a single-select filter row, and the library list.
///
/// The filter lives in [exerciseFilterProvider] and outlives this screen
/// (switching tabs rebuilds it), so the search field starts from the saved
/// query instead of keeping its own text.
class ExerciseListScreen extends ConsumerStatefulWidget {
  const ExerciseListScreen({super.key, this.onPick, this.exclude = const {}});

  /// Set in pick mode: tapping an exercise returns it instead of opening it.
  final ValueChanged<Exercise>? onPick;

  /// Pick mode only: ids already in the workout.
  final Set<String> exclude;

  @override
  ConsumerState<ExerciseListScreen> createState() => _ExerciseListScreenState();
}

class _ExerciseListScreenState extends ConsumerState<ExerciseListScreen> {
  late final _search = TextEditingController(
    text: ref.read(exerciseFilterProvider).query,
  );

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final filter = ref.watch(exerciseFilterProvider);
    final notifier = ref.read(exerciseFilterProvider.notifier);
    final exercises = ref.watch(exerciseListProvider);
    final colors = Theme.of(context).colorScheme;

    final chips = <({String label, bool selected, VoidCallback onTap})>[
      (
        label: 'All',
        selected: filter.group == null && !filter.calisthenicsOnly,
        onTap: () => notifier.select(),
      ),
      (
        label: 'Calisthenics',
        selected: filter.calisthenicsOnly,
        onTap: () => notifier.select(calisthenicsOnly: true),
      ),
      for (final group in MuscleGroup.values)
        (
          label: group.label,
          selected: filter.group == group,
          onTap: () => notifier.select(group: group),
        ),
    ];

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.onPick == null ? 'Exercises' : 'Add exercise'),
        actions: [
          if (widget.onPick == null)
            IconButton(
              tooltip: 'Add custom exercise',
              icon: const Icon(Icons.add),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const CustomExerciseScreen(),
                ),
              ),
            ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: SearchBar(
              controller: _search,
              hintText: 'Search exercises',
              leading: const Icon(Icons.search),
              trailing: [
                if (filter.query.isNotEmpty)
                  IconButton(
                    tooltip: 'Clear search',
                    icon: const Icon(Icons.close),
                    onPressed: () {
                      _search.clear();
                      notifier.search('');
                    },
                  ),
              ],
              elevation: const WidgetStatePropertyAll(0),
              onChanged: notifier.search,
            ),
          ),
          SizedBox(
            height: 48,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: chips.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (_, i) => ChoiceChip(
                label: Text(chips[i].label),
                selected: chips[i].selected,
                onSelected: (_) => chips[i].onTap(),
              ),
            ),
          ),
          Expanded(
            child: exercises.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(child: Text('Could not load: $e')),
              data: (items) => items.isEmpty
                  ? Center(
                      child: Text(
                        'No exercises match',
                        style: TextStyle(color: colors.onSurfaceVariant),
                      ),
                    )
                  : ListView.builder(
                      padding: EdgeInsets.fromLTRB(
                        16,
                        8,
                        16,
                        16 + MediaQuery.paddingOf(context).bottom,
                      ),
                      itemCount: items.length,
                      itemBuilder: (context, i) => _ExerciseTile(
                        exercise: items[i],
                        onPick: widget.onPick,
                        taken: widget.exclude.contains(items[i].id),
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ExerciseTile extends StatelessWidget {
  const _ExerciseTile({
    required this.exercise,
    this.onPick,
    this.taken = false,
  });

  final Exercise exercise;
  final ValueChanged<Exercise>? onPick;

  /// Already in the workout: visible, but not pickable.
  final bool taken;

  @override
  Widget build(BuildContext context) {
    final step = exercise.chainStep == null
        ? ''
        : ' · step ${exercise.chainStep}';
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          minTileHeight: 64,
          leading: Opacity(
            opacity: taken ? 0.4 : 1,
            child: ExerciseThumb(exercise: exercise),
          ),
          title: Text(exercise.name),
          enabled: !taken,
          subtitle: Text(
            taken
                ? 'Already in this workout'
                : '${exercise.muscleGroup.label} · ${exercise.trackingType.label}$step',
          ),
          trailing: onPick == null
              ? const Icon(Icons.chevron_right)
              : IconButton(
                  tooltip: 'Form guide',
                  icon: const Icon(Icons.info_outline),
                  onPressed: () => _openDetail(context),
                ),
          onTap: onPick == null
              ? () => _openDetail(context)
              : () => onPick!(exercise),
        ),
      ),
    );
  }

  void _openDetail(BuildContext context) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => ExerciseDetailScreen(exerciseId: exercise.id),
    ),
  );
}
