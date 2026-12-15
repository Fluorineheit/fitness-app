import 'dart:math' as math;

import '../../exercises/domain/exercise_classification.dart';
import 'training_log.dart';

/// Calendar weeks, Monday to Sunday, in local time.
abstract final class Weeks {
  /// Midnight on the Monday of [local]'s week.
  static DateTime of(DateTime local) =>
      DateTime(local.year, local.month, local.day - (local.weekday - 1));

  /// Moves a Monday by whole weeks (by date, so clock changes don't matter).
  static DateTime shift(DateTime monday, int weeks) =>
      DateTime(monday.year, monday.month, monday.day + 7 * weeks);
}

/// Weeks in a row with at least one workout. Weeks, not days: the plan is a
/// rotation, and rest days are part of it.
class WeekStreak {
  const WeekStreak({
    required this.current,
    required this.best,
    required this.thisWeek,
  });

  /// A week without a workout yet does not break the streak until it ends.
  factory WeekStreak.of(List<LogEntry> log, DateTime now) {
    final workouts = {for (final e in log) e.workoutId: e.startedAt};
    final weeks = {for (final at in workouts.values) Weeks.of(at)};
    final thisWeek = Weeks.of(now);

    int runEndingAt(DateTime week) {
      var n = 0;
      while (weeks.contains(Weeks.shift(week, -n))) {
        n++;
      }
      return n;
    }

    return WeekStreak(
      current: runEndingAt(
        weeks.contains(thisWeek) ? thisWeek : Weeks.shift(thisWeek, -1),
      ),
      best: weeks.map(runEndingAt).fold(0, math.max),
      thisWeek: workouts.values.where((at) => Weeks.of(at) == thisWeek).length,
    );
  }

  final int current;
  final int best;

  /// Workouts so far this week.
  final int thisWeek;
}

abstract final class HardSets {
  /// Hard sets per muscle group in the week of [monday], most first.
  static Map<MuscleGroup, int> inWeek(List<LogEntry> log, DateTime monday) {
    final counts = <MuscleGroup, int>{};
    for (final e in log) {
      if (!e.isHard || Weeks.of(e.startedAt) != monday) continue;
      counts[e.group] = (counts[e.group] ?? 0) + 1;
    }
    return Map.fromEntries(
      counts.entries.toList()..sort(
        (a, b) => a.value != b.value
            ? b.value.compareTo(a.value)
            : a.key.index.compareTo(b.key.index),
      ),
    );
  }
}
