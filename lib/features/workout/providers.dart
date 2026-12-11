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

/// Finished workouts, newest first.
final historyProvider = StreamProvider.autoDispose<List<WorkoutSummary>>(
  (ref) => ref.watch(workoutRepositoryProvider).watchHistory(),
);
