import 'dart:math' as math;

import '../../exercises/domain/exercise_classification.dart';

/// Warm-up sets ("W") are excluded from progression, PRs, volume and the RPE
/// estimate (DESIGN.md › Workout flow).
enum SetKind { warmup, working }

/// The values of one set, independent of how it is stored.
///
/// - weight × reps: [weightKg] is the load, never negative.
/// - bodyweight reps: [weightKg] is added (+) or assisted (−) load, 0 = none.
/// - hold: only [seconds].
class SetValues {
  const SetValues({this.weightKg, this.reps, this.seconds});

  final double? weightKg;
  final int? reps;
  final int? seconds;

  /// Steps one value by a delta and keeps the set valid for [type]
  /// (see [SetLimits]): a loaded lift never drops below [minLoad], usually
  /// one load step for its equipment.
  SetValues adjust(
    TrackingType type, {
    double weightDelta = 0,
    int repsDelta = 0,
    int secondsDelta = 0,
    double minLoad = 0,
  }) {
    var weight = _round((weightKg ?? 0) + weightDelta);
    if (type == TrackingType.weightReps) weight = math.max(minLoad, weight);
    return SetValues(
      weightKg: type == TrackingType.hold ? null : weight,
      reps: type == TrackingType.hold
          ? null
          : math.max(SetLimits.minReps, (reps ?? 0) + repsDelta),
      seconds: type == TrackingType.hold
          ? math.max(SetLimits.minHoldSeconds, (seconds ?? 0) + secondsDelta)
          : null,
    );
  }

  /// Takes the load of [other] and keeps this set's reps or seconds.
  SetValues withLoadOf(SetValues other) =>
      SetValues(weightKg: other.weightKg, reps: reps, seconds: seconds);

  static double _round(double kg) => (kg * 100).roundToDouble() / 100;

  @override
  bool operator ==(Object other) =>
      other is SetValues &&
      other.weightKg == weightKg &&
      other.reps == reps &&
      other.seconds == seconds;

  @override
  int get hashCode => Object.hash(weightKg, reps, seconds);

  @override
  String toString() => 'SetValues($weightKg kg, $reps reps, $seconds s)';
}

/// The smallest set worth logging. A loaded lift also needs at least one
/// load step of weight ([LoadStep.forEquipment]); bodyweight may be 0 added.
abstract final class SetLimits {
  static const minReps = 1;
  static const minHoldSeconds = LoadStep.holdSeconds;
}

/// Stepper increments (DESIGN.md › Progression engine). An exercise's own
/// increment (set on its form guide) wins over [forEquipment].
abstract final class LoadStep {
  static const holdSeconds = 5;

  /// What the form guide offers, in kg.
  static const choices = [0.5, 1.0, 1.25, 2.0, 2.5, 4.0, 5.0, 10.0];

  /// The built-in step, before any gym-wide setting ([LoadSteps]).
  static double forEquipment(String? equipment) =>
      const LoadSteps().forEquipment(equipment);
}

/// Kinds of equipment that share a weight step (Settings › Weight steps).
enum EquipmentGroup {
  barbell('Barbell', 'Barbells and EZ bars', 2.5),
  dumbbell('Dumbbell', 'Dumbbells', 2),
  kettlebell('Kettlebell', 'Kettlebells', 4),
  machine('Machine', 'Machines and cables', 5),
  bodyweight('Bodyweight', 'Added or assisted load', 2.5),
  other('Other', 'Everything else, custom exercises too', 2.5);

  const EquipmentGroup(this.label, this.description, this.defaultStep);
  final String label;
  final String description;
  final double defaultStep;

  /// From the dataset's equipment text.
  static EquipmentGroup of(String? equipment) =>
      switch (equipment?.trim().toLowerCase()) {
        'barbell' || 'e-z curl bar' => barbell,
        'dumbbell' => dumbbell,
        'kettlebells' => kettlebell,
        'machine' || 'cable' => machine,
        'body only' => bodyweight,
        _ => other,
      };
}

/// The gym's weight step per [EquipmentGroup]: the ones set in Settings,
/// else the defaults. An exercise's own step (form guide) wins over both.
class LoadSteps {
  const LoadSteps([this.custom = const {}]);

  /// Only steps that differ from the default.
  final Map<EquipmentGroup, double> custom;

  double of(EquipmentGroup group) => custom[group] ?? group.defaultStep;

  double forEquipment(String? equipment) => of(EquipmentGroup.of(equipment));

  /// Sets one group's step; null or the default removes the custom one.
  LoadSteps withStep(EquipmentGroup group, double? kg) => LoadSteps({
    for (final e in custom.entries)
      if (e.key != group) e.key: e.value,
    if (kg != null && kg > 0 && kg != group.defaultStep) group: kg,
  });

  Map<String, double> toJson() => {
    for (final e in custom.entries) e.key.name: e.value,
  };

  /// Unknown groups and values that are not positive numbers are ignored.
  static LoadSteps fromJson(Map<String, Object?> json) => LoadSteps({
    for (final g in EquipmentGroup.values)
      if (json[g.name] case final num kg when kg > 0) g: kg.toDouble(),
  });

  @override
  bool operator ==(Object other) =>
      other is LoadSteps &&
      other.custom.length == custom.length &&
      custom.entries.every((e) => other.custom[e.key] == e.value);

  @override
  int get hashCode => Object.hashAllUnordered(
    custom.entries.map((e) => Object.hash(e.key, e.value)),
  );

  @override
  String toString() => 'LoadSteps($custom)';
}

/// A routine's target for each working set: [min]–[max] reps, or seconds for
/// a hold. min == max is a fixed target ("5 reps"). The progression engine
/// (M3) adds load once every set reaches [max].
class TargetRange {
  const TargetRange(this.min, this.max);

  final int min;
  final int max;

  static const maxReps = 50;
  static const maxHoldSeconds = 600;

  /// Heavy lifts 6–10, light ones 10–15; holds 20–40 s.
  static TargetRange defaults(TrackingType type, LoadClass loadClass) =>
      switch (type) {
        TrackingType.hold => const TargetRange(20, 40),
        _ when loadClass == LoadClass.heavy => const TargetRange(6, 10),
        _ => const TargetRange(10, 15),
      };

  /// Reps move by 1, holds by [LoadStep.holdSeconds].
  static int step(TrackingType type) =>
      type == TrackingType.hold ? LoadStep.holdSeconds : 1;

  /// Moves [min] or [max] and keeps the range valid: within [SetLimits] and
  /// the caps, and min ≤ max (moving one past the other drags it along).
  TargetRange adjust(TrackingType type, {int minDelta = 0, int maxDelta = 0}) {
    final hold = type == TrackingType.hold;
    final floor = hold ? SetLimits.minHoldSeconds : SetLimits.minReps;
    final cap = hold ? maxHoldSeconds : maxReps;
    final lo = (min + minDelta).clamp(floor, cap);
    final hi = (max + maxDelta).clamp(floor, cap);
    if (minDelta != 0) return TargetRange(lo, math.max(lo, hi));
    return TargetRange(math.min(lo, hi), hi);
  }

  /// "8–12 reps", "5 reps", "20–40 s".
  String format(TrackingType type) {
    final unit = type == TrackingType.hold ? 's' : 'reps';
    return min == max ? '$min $unit' : '$min–$max $unit';
  }

  @override
  bool operator ==(Object other) =>
      other is TargetRange && other.min == min && other.max == max;

  @override
  int get hashCode => Object.hash(min, max);

  @override
  String toString() => 'TargetRange($min–$max)';
}

/// What a new set starts with before the progression engine (M3) exists.
abstract final class SetPrefill {
  /// Working sets created when an exercise is added: as many as last time,
  /// or 3 for an exercise never done before.
  static int initialWorkingSets(int lastSessionWorkingSets) =>
      lastSessionWorkingSets == 0 ? 3 : lastSessionWorkingSets;

  /// The previous set of the same kind in this session wins, then the set
  /// at the same index last session (or its last set), then [defaults] with
  /// a working set's reps (or seconds) at the bottom of [target].
  /// Copied values are raised to [SetLimits] if an older set was below them.
  static SetValues forNewSet({
    required TrackingType type,
    required SetKind kind,
    required int index,
    required List<SetValues> lastSession,
    SetValues? previousInSession,
    String? equipment,
    TargetRange? target,
    double? loadStep,
  }) {
    final fresh = defaults(type, kind, equipment);
    final source =
        previousInSession ??
        (lastSession.isNotEmpty
            ? lastSession[math.min(index, lastSession.length - 1)]
            : target == null || kind == SetKind.warmup
            ? fresh
            : type == TrackingType.hold
            ? SetValues(seconds: target.min)
            : SetValues(weightKg: fresh.weightKg, reps: target.min));
    return source.adjust(
      type,
      minLoad: loadStep ?? LoadStep.forEquipment(equipment),
    );
  }

  static SetValues defaults(
    TrackingType type,
    SetKind kind,
    String? equipment,
  ) {
    final warmup = kind == SetKind.warmup;
    return switch (type) {
      TrackingType.weightReps => SetValues(
        weightKg: switch (equipment?.trim().toLowerCase()) {
          'dumbbell' || 'e-z curl bar' => 10,
          'kettlebells' => 12,
          _ => 20,
        },
        reps: warmup ? 10 : 8,
      ),
      TrackingType.bodyweightReps => SetValues(
        weightKg: 0,
        reps: warmup ? 10 : 8,
      ),
      TrackingType.hold => SetValues(seconds: warmup ? 20 : 30),
    };
  }
}

/// Short, readable text for sets: "60 kg × 8", "Assist 20 kg × 6", "45 s".
abstract final class SetFormat {
  static String weight(double kg) {
    if (kg == kg.roundToDouble()) return kg.toInt().toString();
    return kg
        .toStringAsFixed(2)
        .replaceFirst(RegExp(r'0+$'), '')
        .replaceFirst(RegExp(r'\.$'), '');
  }

  /// The load part alone: "60 kg", "BW", "BW +10 kg", "Assist 20 kg".
  static String load(TrackingType type, SetValues v) {
    final kg = v.weightKg ?? 0;
    return switch (type) {
      TrackingType.weightReps => '${weight(kg)} kg',
      TrackingType.bodyweightReps when kg > 0 => 'BW +${weight(kg)} kg',
      TrackingType.bodyweightReps when kg < 0 => 'Assist ${weight(-kg)} kg',
      TrackingType.bodyweightReps => 'BW',
      TrackingType.hold => '',
    };
  }

  static String one(TrackingType type, SetValues v) => type == TrackingType.hold
      ? '${v.seconds ?? 0} s'
      : '${load(type, v)} × ${v.reps ?? 0}';

  /// Consecutive sets with the same load are merged:
  /// "60 kg × 8, 8, 7 · 62.5 kg × 6", or "30, 30, 25 s" for holds.
  static String summary(TrackingType type, List<SetValues> sets) {
    if (sets.isEmpty) return '';
    if (type == TrackingType.hold) {
      return '${sets.map((s) => s.seconds ?? 0).join(', ')} s';
    }
    final groups = <({String load, List<int> reps})>[];
    for (final s in sets) {
      final l = load(type, s);
      if (groups.isNotEmpty && groups.last.load == l) {
        groups.last.reps.add(s.reps ?? 0);
      } else {
        groups.add((load: l, reps: [s.reps ?? 0]));
      }
    }
    return groups.map((g) => '${g.load} × ${g.reps.join(', ')}').join(' · ');
  }

  /// "42:10" under an hour, "1:05:03" from an hour.
  static String duration(Duration d) {
    String two(int n) => n.toString().padLeft(2, '0');
    final h = d.inHours;
    final m = d.inMinutes % 60;
    final s = d.inSeconds % 60;
    return h > 0 ? '$h:${two(m)}:${two(s)}' : '$m:${two(s)}';
  }
}
