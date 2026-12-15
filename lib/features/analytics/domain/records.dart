import 'dart:math' as math;

import '../../exercises/domain/exercise_classification.dart';
import '../../workout/domain/progression.dart';
import 'training_log.dart';

/// What a set was the best at when it was done.
enum PrKind {
  /// More load than ever (or less assistance).
  heaviest('Heaviest'),

  /// More reps than ever at a load used before, counting heavier loads too.
  reps('Most reps'),

  /// Best estimated one-rep max.
  e1rm('Best e1RM'),

  /// Longest hold.
  longest('Longest hold');

  const PrKind(this.label);
  final String label;
}

/// The PRs of one exercise in one workout: its last PR set and every kind
/// reached that day.
class PrEvent {
  const PrEvent(this.entry, this.kinds);

  final LogEntry entry;
  final Set<PrKind> kinds;
}

/// An exercise's best sets so far.
class ExerciseRecord {
  const ExerciseRecord({required this.best, this.bestE1rm, this.e1rm});

  /// The heaviest set (most reps at that load), or the longest hold.
  final LogEntry best;

  /// The set behind [e1rm]; null without a loaded set of ≤ 12 reps.
  final LogEntry? bestE1rm;
  final double? e1rm;
}

/// Personal records (DESIGN.md › Journal and analytics).
abstract final class Records {
  /// Estimated max from the reps actually done: RIR answers are left out, so
  /// a hopeful guess cannot make a PR.
  static double? e1rmOf(LogEntry e) {
    final kg = e.values.weightKg;
    final reps = e.values.reps;
    if (e.type != TrackingType.weightReps ||
        kg == null ||
        kg <= 0 ||
        reps == null ||
        reps < 1 ||
        reps > Epley.maxReps) {
      return null;
    }
    return Epley.e1rm(kg, reps);
  }

  /// Which sets of [log] (oldest first) are PRs: they beat everything before
  /// them, and nothing later in the same workout beat them. So working up in
  /// weight marks the top set, not every step. An exercise's first workout
  /// only sets the baseline.
  static Map<String, Set<PrKind>> find(List<LogEntry> log) {
    final bests = <String, _Bests>{};
    final prs = <String, Set<PrKind>>{};
    // The PR sets so far of each exercise's latest workout.
    final standing = <String, List<LogEntry>>{};
    for (final e in log) {
      final best = bests.putIfAbsent(e.exerciseId, () => _Bests(e.workoutId));
      final kinds = best.add(e);
      if (e.workoutId == best.firstWorkout) continue;

      final earlier = standing.putIfAbsent(e.exerciseId, () => []);
      if (earlier.isNotEmpty && earlier.first.workoutId != e.workoutId) {
        earlier.clear();
      }
      for (final pr in earlier) {
        prs[pr.setId]?.removeWhere((k) => _beats(k, e, pr));
      }
      if (kinds.isNotEmpty) {
        prs[e.setId] = kinds;
        earlier.add(e);
      }
    }
    return prs..removeWhere((_, kinds) => kinds.isEmpty);
  }

  /// Whether [later] takes the [kind] record away from [pr].
  static bool _beats(PrKind kind, LogEntry later, LogEntry pr) {
    final load = later.values.weightKg ?? 0;
    final prLoad = pr.values.weightKg ?? 0;
    return switch (kind) {
      PrKind.heaviest => load > prLoad,
      PrKind.reps =>
        load >= prLoad && (later.values.reps ?? 0) > (pr.values.reps ?? 0),
      PrKind.e1rm => (e1rmOf(later) ?? 0) > (e1rmOf(pr) ?? 0) + 1e-9,
      PrKind.longest => (later.values.seconds ?? 0) > (pr.values.seconds ?? 0),
    };
  }

  /// PRs newest first, one per exercise and workout.
  static List<PrEvent> events(
    List<LogEntry> log,
    Map<String, Set<PrKind>> prs,
  ) {
    final merged = <(String, String), PrEvent>{};
    for (final e in log) {
      final kinds = prs[e.setId];
      if (kinds == null) continue;
      final key = (e.workoutId, e.exerciseId);
      merged[key] = PrEvent(e, {...?merged[key]?.kinds, ...kinds});
    }
    return merged.values.toList().reversed.toList();
  }

  /// Current records per exercise, by name.
  static List<ExerciseRecord> current(List<LogEntry> log) {
    final best = <String, LogEntry>{};
    final bestE1rm = <String, (LogEntry, double)>{};
    for (final e in log) {
      final b = best[e.exerciseId];
      if (b == null || _compare(e, b) > 0) best[e.exerciseId] = e;
      final max = e1rmOf(e);
      if (max != null && max > (bestE1rm[e.exerciseId]?.$2 ?? 0)) {
        bestE1rm[e.exerciseId] = (e, max);
      }
    }
    return [
      for (final MapEntry(key: id, value: e) in best.entries)
        ExerciseRecord(
          best: e,
          bestE1rm: bestE1rm[id]?.$1,
          e1rm: bestE1rm[id]?.$2,
        ),
    ]..sort((a, b) => a.best.exerciseName.compareTo(b.best.exerciseName));
  }

  /// The best e1RM of each day an exercise was done, oldest first.
  static List<({DateTime at, double e1rm})> trend(
    List<LogEntry> log,
    String exerciseId,
  ) {
    final points = <DateTime, double>{};
    for (final e in log) {
      if (e.exerciseId != exerciseId) continue;
      final max = e1rmOf(e);
      if (max == null) continue;
      final at = e.startedAt;
      final day = DateTime(at.year, at.month, at.day);
      points[day] = math.max(max, points[day] ?? 0);
    }
    return [for (final p in points.entries) (at: p.key, e1rm: p.value)];
  }

  /// Seconds for holds; load, then reps, for the rest.
  static int _compare(LogEntry a, LogEntry b) {
    if (a.type == TrackingType.hold) {
      return (a.values.seconds ?? 0).compareTo(b.values.seconds ?? 0);
    }
    final load = (a.values.weightKg ?? 0).compareTo(b.values.weightKg ?? 0);
    return load != 0
        ? load
        : (a.values.reps ?? 0).compareTo(b.values.reps ?? 0);
  }
}

/// Running bests of one exercise.
class _Bests {
  _Bests(this.firstWorkout);

  final String firstWorkout;
  final _repsAt = <double, int>{};
  double? _load;
  double? _e1rm;
  int? _seconds;

  /// Adds a set and says which earlier bests it beat.
  Set<PrKind> add(LogEntry e) {
    final kinds = <PrKind>{};
    if (e.type == TrackingType.hold) {
      final seconds = e.values.seconds ?? 0;
      if (_seconds case final s? when seconds > s) kinds.add(PrKind.longest);
      _seconds = math.max(seconds, _seconds ?? 0);
      return kinds;
    }

    final load = e.values.weightKg ?? 0;
    final reps = e.values.reps ?? 0;
    if (_load case final l? when load > l) kinds.add(PrKind.heaviest);
    if (_repsAt.containsKey(load)) {
      final before = [
        for (final MapEntry(key: kg, value: n) in _repsAt.entries)
          if (kg >= load) n,
      ].reduce(math.max);
      if (reps > before) kinds.add(PrKind.reps);
    }
    final max = Records.e1rmOf(e);
    if (max != null) {
      if (_e1rm case final m? when max > m + 1e-9) kinds.add(PrKind.e1rm);
      _e1rm = math.max(max, _e1rm ?? 0);
    }
    _load = math.max(load, _load ?? load);
    _repsAt[load] = math.max(reps, _repsAt[load] ?? 0);
    return kinds;
  }
}
