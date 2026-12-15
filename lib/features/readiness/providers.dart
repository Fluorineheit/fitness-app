import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/app_database.dart';
import '../../core/db/database_provider.dart';
import 'data/bodyweight_repository.dart';

final bodyweightRepositoryProvider = Provider(
  (ref) => BodyweightRepository(ref.watch(databaseProvider)),
);

/// The bodyweight log, newest day first.
final bodyweightsProvider = StreamProvider.autoDispose<List<Bodyweight>>(
  (ref) => ref.watch(bodyweightRepositoryProvider).watchAll(),
);

/// Workouts whose check-in card was skipped in this app session.
class SkippedCheckIns extends Notifier<Set<String>> {
  @override
  Set<String> build() => const {};

  void skip(String workoutId) => state = {...state, workoutId};
}

final skippedCheckInsProvider = NotifierProvider<SkippedCheckIns, Set<String>>(
  SkippedCheckIns.new,
);
