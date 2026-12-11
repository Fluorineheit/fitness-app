/// Where an exercise row comes from. Only `custom` rows are user data.
enum ExerciseSource { dataset, calisthenics, custom }

/// How a set of an exercise is logged (DESIGN.md › Exercises and form).
/// A progression variation is not a separate type: it is an exercise that
/// belongs to a chain, logged with one of these types.
enum TrackingType {
  weightReps('Weight × reps'),
  bodyweightReps('Bodyweight ± load'),
  hold('Timed hold');

  const TrackingType(this.label);
  final String label;
}

/// Decides the default rest: heavy 3:00, light 2:00.
enum LoadClass {
  heavy('Heavy', Duration(minutes: 3)),
  light('Light', Duration(minutes: 2));

  const LoadClass(this.label, this.defaultRest);
  final String label;
  final Duration defaultRest;
}

/// Coarse groups used for filtering and weekly-sets analytics.
enum MuscleGroup {
  back('Back'),
  chest('Chest'),
  shoulders('Shoulders'),
  arms('Arms'),
  legs('Legs'),
  core('Core'),
  other('Other');

  const MuscleGroup(this.label);
  final String label;
}

/// Rules that turn the open dataset's free-text fields into our types.
abstract final class ExerciseClassification {
  static const _groupByMuscle = {
    'lats': MuscleGroup.back,
    'middle back': MuscleGroup.back,
    'lower back': MuscleGroup.back,
    'traps': MuscleGroup.back,
    'chest': MuscleGroup.chest,
    'shoulders': MuscleGroup.shoulders,
    'biceps': MuscleGroup.arms,
    'triceps': MuscleGroup.arms,
    'forearms': MuscleGroup.arms,
    'quadriceps': MuscleGroup.legs,
    'hamstrings': MuscleGroup.legs,
    'glutes': MuscleGroup.legs,
    'calves': MuscleGroup.legs,
    'abductors': MuscleGroup.legs,
    'adductors': MuscleGroup.legs,
    'abdominals': MuscleGroup.core,
  };

  static MuscleGroup muscleGroup(String? primaryMuscle) =>
      _groupByMuscle[primaryMuscle?.trim().toLowerCase()] ?? MuscleGroup.other;

  /// Static force means a hold; no equipment means bodyweight; anything else
  /// is loaded with external weight.
  static TrackingType trackingType({String? equipment, String? force}) {
    if (force?.toLowerCase() == 'static') return TrackingType.hold;
    if (equipment?.toLowerCase() == 'body only') {
      return TrackingType.bodyweightReps;
    }
    return TrackingType.weightReps;
  }

  /// Compound lifts rest longer; isolation and unknown default to light.
  static LoadClass loadClass(String? mechanic) =>
      mechanic?.toLowerCase() == 'compound' ? LoadClass.heavy : LoadClass.light;
}
