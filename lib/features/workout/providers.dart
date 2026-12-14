import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/app_database.dart';
import '../../core/db/database_provider.dart';
import 'data/workout_repository.dart';

final workoutRepositoryProvider = Provider(
  (ref) => WorkoutRepository(ref.watch(databaseProvider)),
);

/// The workout in progress, if any.
final activeWorkoutProvider = StreamProvider<Workout?>(
  (ref) => ref.watch(workoutRepositoryProvider).watchActive(),
);

final workoutProvider = StreamProvider.autoDispose.family<WorkoutView?, String>(
  (ref, id) => ref.watch(workoutRepositoryProvider).watchWorkout(id),
);

/// Exercise cards (by workout-exercise id) collapsed on the workout screen.
/// Kept for the app session so leaving and resuming the workout keeps them;
/// not saved, so a restart shows everything again.
class CollapsedExercises extends Notifier<Set<String>> {
  @override
  Set<String> build() => const {};

  void toggle(String entryId) => state = state.contains(entryId)
      ? ({...state}..remove(entryId))
      : {...state, entryId};

  void setAll(Iterable<String> entryIds, {required bool collapsed}) => state =
      collapsed ? {...state, ...entryIds} : ({...state}..removeAll(entryIds));
}

final collapsedExercisesProvider =
    NotifierProvider<CollapsedExercises, Set<String>>(CollapsedExercises.new);

/// Finished workouts, newest first.
final historyProvider = StreamProvider.autoDispose<List<WorkoutSummary>>(
  (ref) => ref.watch(workoutRepositoryProvider).watchHistory(),
);
