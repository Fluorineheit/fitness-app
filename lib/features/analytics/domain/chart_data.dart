import 'dart:math' as math;

import '../../readiness/domain/readiness.dart';
import 'records.dart';
import 'training_log.dart';

/// A value axis with round ticks around the data.
class NiceScale {
  const NiceScale(this.min, this.max, this.step);

  /// About [ticks] steps of 1, 2 or 5 × 10ⁿ (at least [minStep]) covering
  /// [values], with room when they are all the same. [fromZero] for columns.
  factory NiceScale.around(
    Iterable<double> values, {
    int ticks = 4,
    double minStep = 1,
    bool fromZero = false,
  }) {
    var lo = fromZero ? 0.0 : values.reduce(math.min);
    var hi = values.reduce(math.max);
    if (hi - lo < minStep * 2) {
      if (!fromZero) lo -= minStep;
      hi += minStep;
    }
    final rough = (hi - lo) / ticks;
    final power = math.pow(10, (math.log(rough) / math.ln10).floor());
    final step = math.max(
      minStep,
      power *
          [1.0, 2.0, 5.0, 10.0].firstWhere((m) => m * power >= rough - 1e-9),
    );
    double snap(double v) => (v * 1e6).roundToDouble() / 1e6;
    return NiceScale(
      snap((lo / step + 1e-9).floorToDouble() * step),
      snap((hi / step - 1e-9).ceilToDouble() * step),
      step,
    );
  }

  final double min;
  final double max;
  final double step;
}

/// Training days for the consistency heatmap.
abstract final class TrainingDays {
  /// Done working sets by local day. Stretches count here: the day was
  /// trained, even if its sets are not hard ones.
  static Map<DateTime, int> sets(List<LogEntry> log) {
    final days = <DateTime, int>{};
    for (final e in log) {
      final at = e.startedAt;
      final day = DateTime(at.year, at.month, at.day);
      days[day] = (days[day] ?? 0) + 1;
    }
    return days;
  }

  /// 0 = rest, then 1–9, 10–19 and 20 or more sets.
  static int level(int sets) => switch (sets) {
    <= 0 => 0,
    < 10 => 1,
    < 20 => 2,
    _ => 3,
  };
}

/// How long workouts took.
abstract final class WorkoutLengths {
  /// Longer than this, the workout was left open rather than trained.
  static const leftOpen = Duration(hours: 4);

  static bool isPlausible(Duration d) => d > Duration.zero && d <= leftOpen;
}

/// How a workout went against the recent ones, with its check-in.
class ReadinessPoint {
  const ReadinessPoint({
    required this.at,
    required this.readiness,
    required this.change,
  });

  final DateTime at;
  final Readiness readiness;

  /// e1RM against the recent average in percent: +2.0 = 2 % stronger.
  final double change;
}

/// Sleep and energy against strength. Lifts have different maxes and all
/// grow over time, so each is compared with its own average over the last
/// [window] workouts that had it.
abstract final class ReadinessEffect {
  static const window = 3;

  /// Fewer points than this say nothing yet.
  static const enough = 5;

  /// One point per workout with a check-in and a lift that was done before:
  /// the mean change over its lifts. Oldest first.
  static List<ReadinessPoint> points(
    List<LogEntry> log,
    Map<String, Readiness> checkIns,
  ) {
    final at = <String, DateTime>{};
    final best = <String, Map<String, double>>{};
    for (final e in log) {
      final max = Records.e1rmOf(e);
      if (max == null) continue;
      at[e.workoutId] = e.startedAt;
      final lifts = best.putIfAbsent(e.workoutId, () => {});
      lifts[e.exerciseId] = math.max(max, lifts[e.exerciseId] ?? 0);
    }

    final recent = <String, List<double>>{};
    final points = <ReadinessPoint>[];
    for (final MapEntry(key: workout, value: lifts) in best.entries) {
      final changes = <double>[];
      for (final MapEntry(key: exercise, value: max) in lifts.entries) {
        final before = recent.putIfAbsent(exercise, () => []);
        if (before.isNotEmpty) changes.add((max / _mean(before) - 1) * 100);
        before.add(max);
        if (before.length > window) before.removeAt(0);
      }
      final readiness = checkIns[workout];
      if (changes.isEmpty || readiness == null || readiness.isEmpty) continue;
      points.add(
        ReadinessPoint(
          at: at[workout]!,
          readiness: readiness,
          change: _mean(changes),
        ),
      );
    }
    return points;
  }

  /// The average change of the points [test] picks; null without any.
  static ({double change, int count})? average(
    Iterable<ReadinessPoint> points,
    bool Function(ReadinessPoint) test,
  ) {
    final picked = [
      for (final p in points)
        if (test(p)) p.change,
    ];
    if (picked.isEmpty) return null;
    return (change: _mean(picked), count: picked.length);
  }

  static double _mean(List<double> v) => v.reduce((a, b) => a + b) / v.length;
}
