import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../core/db/app_database.dart';
import '../../core/db/database_provider.dart';
import 'data/exercise_photo_cache.dart';
import 'data/exercise_repository.dart';
import 'domain/exercise_classification.dart';

final exerciseRepositoryProvider = Provider(
  (ref) => ExerciseRepository(ref.watch(databaseProvider)),
);

final exercisePhotoCacheProvider = Provider(
  (ref) => ExercisePhotoCache(http.Client()),
);

/// One exercise photo file, remembered once loaded: a thumbnail built anew
/// (scrolling back, or the copy that follows your finger while reordering)
/// shows it at once instead of flashing the placeholder for a frame.
final exercisePhotoFileProvider = FutureProvider.family<File?, String>(
  (ref, path) => ref.watch(exercisePhotoCacheProvider).photo(path),
);

class ExerciseFilterNotifier extends Notifier<ExerciseFilter> {
  @override
  ExerciseFilter build() => const ExerciseFilter();

  void search(String query) => state = ExerciseFilter(
    query: query,
    group: state.group,
    calisthenicsOnly: state.calisthenicsOnly,
  );

  /// Both `null`/false = "All".
  void select({MuscleGroup? group, bool calisthenicsOnly = false}) =>
      state = ExerciseFilter(
        query: state.query,
        group: group,
        calisthenicsOnly: calisthenicsOnly,
      );
}

final exerciseFilterProvider =
    NotifierProvider<ExerciseFilterNotifier, ExerciseFilter>(
      ExerciseFilterNotifier.new,
      // Overridden in a nested scope by the exercise picker.
      dependencies: const [],
    );

final exerciseListProvider = StreamProvider.autoDispose<List<Exercise>>(
  (ref) => ref
      .watch(exerciseRepositoryProvider)
      .watchExercises(ref.watch(exerciseFilterProvider)),
  dependencies: [exerciseFilterProvider],
);

final exerciseDetailProvider = StreamProvider.autoDispose
    .family<ExerciseDetail?, String>(
      (ref, id) => ref.watch(exerciseRepositoryProvider).watchExercise(id),
    );
