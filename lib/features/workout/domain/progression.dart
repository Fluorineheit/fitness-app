import 'dart:math' as math;

import '../../exercises/domain/exercise_classification.dart';
import 'set_rules.dart';

/// Estimated one-rep max (Epley), counting reps in reserve as reps that
/// could still have been done.
abstract final class Epley {
  /// Higher-rep sets estimate the max poorly and are left out.
  static const maxReps = 12;

  static double e1rm(double kg, int reps, {int rir = 0}) =>
      kg * (1 + (reps + rir) / 30);

  /// Reps [e1rm] predicts at [kg] to failure (may be fractional).
  static double repsAt(double e1rm, double kg) => 30 * (e1rm / kg - 1);
}

/// Conservative loading (DESIGN.md › Progression engine): never plan a load
/// above RPE 8 (two reps in reserve) for at least [minReps] reps.
abstract final class RpeCap {
  static const minReps = 5;
  static const reserve = 2;

  /// `load ≤ e1RM ÷ (1 + (targetReps + 2) / 30)`, with targetReps ≥ 5.
  static double maxLoad(double e1rm, int targetReps) =>
      e1rm / (1 + (math.max(minReps, targetReps) + reserve) / 30);
}

/// Reps in reserve when the RIR prompt was skipped: what the previous best
/// e1RM predicts at this load, minus the reps done; null without one.
abstract final class RirEstimate {
  static const max = 5;

  static int? of(SetValues set, {double? previousE1rm}) {
    final kg = set.weightKg;
    final reps = set.reps;
    if (previousE1rm == null || kg == null || kg <= 0 || reps == null) {
      return null;
    }
    return (Epley.repsAt(previousE1rm, kg).round() - reps).clamp(0, max);
  }
}

/// A done working set as the engine sees it.
class LoggedSet {
  const LoggedSet(this.values, {this.restBeforeSeconds, this.rir});

  final SetValues values;

  /// Rest taken before this set (saved on the set before it); null for the
  /// first set or when no rest timer ran.
  final int? restBeforeSeconds;

  /// Reps in reserve from the RIR prompt; null when not asked or skipped.
  final int? rir;
}

/// The working sets of one exercise in one finished workout, in order, with
/// the target they were done against (null if added without one).
class PastSession {
  const PastSession(this.sets, {this.target});

  final List<LoggedSet> sets;
  final TargetRange? target;
}

enum SetResult {
  /// Reached the top of the range.
  hit,

  /// Within the range, below the top.
  inRange,

  /// Below the bottom of the range.
  miss,

  /// Fell short of the top after a short rest: counts neither way.
  excused,
}

enum SessionOutcome {
  /// Every counted set reached the top.
  hit,

  /// No miss, but not every set reached the top yet.
  holding,

  /// At least one counted set below the bottom of the range.
  missed,
}

enum SuggestionKind {
  /// No earlier session with a target: start from the prefill defaults.
  none,

  /// Same load, keep adding reps (or seconds) within the range.
  repeat,

  /// Every set reached the top: one increment more, reps to the bottom.
  addLoad,

  /// Every set reached the top, but one increment more would pass RPE 8.
  capped,

  /// Two sessions in a row with a miss: 10 % lighter.
  deload,

  /// Every set reached the top of a calisthenics variation that has a
  /// harder one.
  nextVariation,
}

class Suggestion {
  const Suggestion(this.kind, {this.values, this.from});

  static const none = Suggestion(SuggestionKind.none);

  final SuggestionKind kind;

  /// What every working set starts with; null keeps the usual prefill
  /// (last session's sets one by one).
  final SetValues? values;

  /// The load it moves from (for "+2.5 kg" / "−10 %" text).
  final double? from;

  @override
  bool operator ==(Object other) =>
      other is Suggestion &&
      other.kind == kind &&
      other.values == values &&
      other.from == from;

  @override
  int get hashCode => Object.hash(kind, values, from);

  @override
  String toString() => 'Suggestion($kind, $values, from $from)';
}

/// Double progression with the rules in DESIGN.md › Progression engine.
abstract final class Progression {
  /// A set after less than this share of the target rest is a short rest.
  static const shortRest = 0.7;
  static const deloadFactor = 0.9;

  static SetResult judge(
    LoggedSet set,
    TrackingType type,
    TargetRange target,
    Duration targetRest,
  ) {
    final done =
        (type == TrackingType.hold ? set.values.seconds : set.values.reps) ?? 0;
    if (done >= target.max) return SetResult.hit;
    final rest = set.restBeforeSeconds;
    if (rest != null && rest < targetRest.inSeconds * shortRest) {
      return SetResult.excused;
    }
    return done < target.min ? SetResult.miss : SetResult.inRange;
  }

  /// Null when the session cannot be judged: no target or no sets.
  static SessionOutcome? outcome(
    PastSession session,
    TrackingType type,
    Duration targetRest, {
    TargetRange? fallbackTarget,
  }) {
    final target = session.target ?? fallbackTarget;
    if (target == null || session.sets.isEmpty) return null;
    final counted = [
      for (final s in session.sets)
        if (judge(s, type, target, targetRest) case final r
            when r != SetResult.excused)
          r,
    ];
    if (counted.contains(SetResult.miss)) return SessionOutcome.missed;
    if (counted.isNotEmpty && counted.every((r) => r == SetResult.hit)) {
      return SessionOutcome.hit;
    }
    return SessionOutcome.holding;
  }

  /// Best e1RM over a session's sets of at most [Epley.maxReps] reps; sets
  /// without a known RIR use [RirEstimate] from [previousE1rm], else 0.
  static double? e1rm(PastSession session, {double? previousE1rm}) {
    double? best;
    for (final s in session.sets) {
      final kg = s.values.weightKg;
      final reps = s.values.reps;
      if (kg == null || kg <= 0 || reps == null || reps > Epley.maxReps) {
        continue;
      }
      final rir =
          s.rir ?? RirEstimate.of(s.values, previousE1rm: previousE1rm) ?? 0;
      final e = Epley.e1rm(kg, reps, rir: rir);
      if (best == null || e > best) best = e;
    }
    return best;
  }

  /// What the next session of an exercise should start with.
  ///
  /// [history] is newest first (only the first two are used). [target] is
  /// today's target and judges sessions that had none. [step] is the load
  /// increment; [minLoad] the lightest loaded set allowed.
  static Suggestion suggest({
    required TrackingType type,
    required List<PastSession> history,
    required Duration targetRest,
    required double step,
    TargetRange? target,
    double minLoad = 0,
    bool hasNextVariation = false,
  }) {
    if (history.isEmpty || target == null) return Suggestion.none;
    final last = history.first;
    final outcome = Progression.outcome(
      last,
      type,
      targetRest,
      fallbackTarget: target,
    );
    if (outcome == null) return Suggestion.none;
    final load = last.sets.last.values.weightKg ?? 0;

    if (outcome == SessionOutcome.hit) {
      if (hasNextVariation) {
        return const Suggestion(SuggestionKind.nextVariation);
      }
      if (type == TrackingType.hold) {
        return const Suggestion(SuggestionKind.repeat);
      }
      final next = _round(load + step);
      if (type == TrackingType.weightReps) {
        final previous = history.length > 1 ? e1rm(history[1]) : null;
        final best = e1rm(last, previousE1rm: previous);
        if (best != null && next > RpeCap.maxLoad(best, target.min) + 1e-9) {
          return Suggestion(SuggestionKind.capped, from: load);
        }
      }
      return Suggestion(
        SuggestionKind.addLoad,
        values: SetValues(weightKg: next, reps: target.min),
        from: load,
      );
    }

    final before = history.length > 1
        ? Progression.outcome(
            history[1],
            type,
            targetRest,
            fallbackTarget: target,
          )
        : null;
    if (outcome == SessionOutcome.missed &&
        before == SessionOutcome.missed &&
        type != TrackingType.hold) {
      // Bodyweight: one step less added load, never into assistance.
      final lighter = type == TrackingType.weightReps
          ? math.max(minLoad, _floorTo(load * deloadFactor, step))
          : math.min(load, math.max(0.0, _round(load - step)));
      if (lighter < load) {
        return Suggestion(
          SuggestionKind.deload,
          values: SetValues(weightKg: lighter, reps: target.min),
          from: load,
        );
      }
    }
    return const Suggestion(SuggestionKind.repeat);
  }

  static double _floorTo(double kg, double step) =>
      _round((kg / step + 1e-9).floorToDouble() * step);

  static double _round(double kg) => (kg * 100).roundToDouble() / 100;
}

/// The line under "Target" on an exercise card; null when there is nothing
/// to say.
abstract final class SuggestionText {
  static String? of(
    Suggestion s, {
    required TrackingType type,
    required TargetRange target,
    required double step,
    String? nextName,
  }) {
    final top = type == TrackingType.hold ? '${target.max} s' : '${target.max}';
    final values = s.values;
    return switch (s.kind) {
      SuggestionKind.none => null,
      SuggestionKind.repeat when type == TrackingType.hold =>
        'Aim for ${target.max} s on every set',
      SuggestionKind.repeat =>
        'Same load as last time: aim for ${target.max} reps on every set',
      SuggestionKind.addLoad when values != null =>
        'Every set hit $top last time: now ${SetFormat.one(type, values)}',
      SuggestionKind.deload when values != null =>
        'Reps missed two sessions in a row: deload to '
            '${SetFormat.one(type, values)}',
      SuggestionKind.capped =>
        'Every set hit $top, but +${SetFormat.weight(step)} kg would be above '
            'RPE 8: stay at ${SetFormat.load(type, SetValues(weightKg: s.from ?? 0))}',
      SuggestionKind.nextVariation =>
        'Every set hit $top last time: ready for '
            '${nextName ?? 'the next variation'}',
      SuggestionKind.addLoad || SuggestionKind.deload => null,
    };
  }
}
