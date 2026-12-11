import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/db/app_database.dart';
import '../domain/exercise_classification.dart';
import '../providers.dart';
import 'custom_exercise_screen.dart';
import 'exercise_detail_screen.dart';

/// Exercises tab: search, a single-select filter row, and the library list.
///
/// The filter lives in [exerciseFilterProvider] and outlives this screen
/// (switching tabs rebuilds it), so the search field starts from the saved
/// query instead of keeping its own text.
class ExerciseListScreen extends ConsumerStatefulWidget {
  const ExerciseListScreen({super.key});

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
        title: const Text('Exercises'),
        actions: [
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
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                      itemCount: items.length,
                      itemBuilder: (context, i) =>
                          _ExerciseTile(exercise: items[i]),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ExerciseTile extends StatelessWidget {
  const _ExerciseTile({required this.exercise});

  final Exercise exercise;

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
          minTileHeight: 56,
          title: Text(exercise.name),
          subtitle: Text(
            '${exercise.muscleGroup.label} · ${exercise.trackingType.label}$step',
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => ExerciseDetailScreen(exerciseId: exercise.id),
            ),
          ),
        ),
      ),
    );
  }
}
