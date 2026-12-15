import '../../exercises/domain/exercise_classification.dart';
import '../../workout/domain/set_rules.dart';

/// One done working set with what analytics needs to know about it. A log
/// is a list of these, oldest first.
class LogEntry {
  const LogEntry({
    required this.setId,
    required this.workoutId,
    required this.startedAt,
    required this.exerciseId,
    required this.exerciseName,
    required this.type,
    required this.group,
    required this.values,
    this.category,
  });

  final String setId;
  final String workoutId;

  /// When the workout started, in local time.
  final DateTime startedAt;
  final String exerciseId;
  final String exerciseName;
  final TrackingType type;
  final MuscleGroup group;
  final SetValues values;
  final String? category;

  /// Stretches and cardio are logged but are not hard sets.
  bool get isHard => category != 'stretching' && category != 'cardio';
}
