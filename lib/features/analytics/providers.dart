import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/database_provider.dart';
import 'data/training_log_repository.dart';
import 'domain/records.dart';
import 'domain/training_log.dart';

final trainingLogRepositoryProvider = Provider(
  (ref) => TrainingLogRepository(ref.watch(databaseProvider)),
);

/// Every done working set, oldest first.
final trainingLogProvider = StreamProvider.autoDispose<List<LogEntry>>(
  (ref) => ref.watch(trainingLogRepositoryProvider).watch(),
);

/// PRs by set id; empty until the log has loaded.
final prsProvider = Provider.autoDispose<Map<String, Set<PrKind>>>(
  (ref) => Records.find(ref.watch(trainingLogProvider).value ?? const []),
);

/// PRs newest first, one per exercise and workout.
final prEventsProvider = Provider.autoDispose<List<PrEvent>>(
  (ref) => Records.events(
    ref.watch(trainingLogProvider).value ?? const [],
    ref.watch(prsProvider),
  ),
);

/// Number of exercises with a PR, by workout id.
final prCountsProvider = Provider.autoDispose<Map<String, int>>((ref) {
  final counts = <String, int>{};
  for (final e in ref.watch(prEventsProvider)) {
    counts[e.entry.workoutId] = (counts[e.entry.workoutId] ?? 0) + 1;
  }
  return counts;
});

/// The exercise picked for the strength chart; null = the one done most.
class TrendExercise extends Notifier<String?> {
  @override
  String? build() => null;

  void pick(String exerciseId) => state = exerciseId;
}

final trendExerciseProvider = NotifierProvider<TrendExercise, String?>(
  TrendExercise.new,
);
