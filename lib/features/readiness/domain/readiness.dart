import 'dart:math' as math;

/// The optional check-in before a workout: sleep hours, and sleep quality
/// and energy on a 1–5 scale (DESIGN.md › Journal and analytics).
class Readiness {
  const Readiness({this.sleepHours, this.sleepQuality, this.energy});

  static const sleepStep = 0.5;
  static const maxSleep = 14.0;
  static const defaultSleep = 7.5;
  static const scale = 5;

  final double? sleepHours;
  final int? sleepQuality;
  final int? energy;

  bool get isEmpty =>
      sleepHours == null && sleepQuality == null && energy == null;

  /// Moves sleep by [delta], kept within 0–[maxSleep].
  Readiness stepSleep(double delta) => copyWith(
    sleepHours: math.max(
      0,
      math.min(maxSleep, (sleepHours ?? defaultSleep) + delta),
    ),
  );

  Readiness copyWith({
    double? sleepHours,
    int? Function()? sleepQuality,
    int? Function()? energy,
  }) => Readiness(
    sleepHours: sleepHours ?? this.sleepHours,
    sleepQuality: sleepQuality == null ? this.sleepQuality : sleepQuality(),
    energy: energy == null ? this.energy : energy(),
  );

  /// "Slept 7.5 h · sleep 4/5 · energy 3/5"; empty when nothing is set.
  String get summary => [
    if (sleepHours case final h?) 'Slept ${_hours(h)} h',
    if (sleepQuality case final q?) 'sleep $q/$scale',
    if (energy case final e?) 'energy $e/$scale',
  ].join(' · ');

  static String _hours(double h) =>
      h == h.roundToDouble() ? h.toInt().toString() : h.toStringAsFixed(1);

  @override
  bool operator ==(Object other) =>
      other is Readiness &&
      other.sleepHours == sleepHours &&
      other.sleepQuality == sleepQuality &&
      other.energy == energy;

  @override
  int get hashCode => Object.hash(sleepHours, sleepQuality, energy);

  @override
  String toString() => 'Readiness($summary)';
}

/// Bodyweight readings: one per local day, in kg with one decimal.
abstract final class BodyweightRules {
  static const step = 0.1;
  static const min = 20.0;
  static const max = 300.0;
  static const fallback = 70.0;

  static double clamp(double kg) =>
      (kg.clamp(min, max) * 10).roundToDouble() / 10;

  /// The local date as stored: "2026-12-15".
  static String day(DateTime local) =>
      '${local.year}-${local.month.toString().padLeft(2, '0')}-'
      '${local.day.toString().padLeft(2, '0')}';

  /// Back from [day] to a local date.
  static DateTime parseDay(String day) => DateTime.parse(day);

  /// "+0.4 kg", "−1.2 kg", "±0 kg".
  static String change(double kg) {
    final r = (kg * 10).round() / 10;
    if (r == 0) return '±0 kg';
    final text = r.abs().toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), '');
    return '${r > 0 ? '+' : '−'}$text kg';
  }
}
