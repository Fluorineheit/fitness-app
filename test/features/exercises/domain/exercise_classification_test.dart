import 'package:flutter_test/flutter_test.dart';
import 'package:gym_tracker/features/exercises/domain/exercise_classification.dart';

void main() {
  group('muscleGroup', () {
    final cases = <String?, MuscleGroup>{
      'lats': MuscleGroup.back,
      'middle back': MuscleGroup.back,
      'traps': MuscleGroup.back,
      'chest': MuscleGroup.chest,
      'shoulders': MuscleGroup.shoulders,
      'triceps': MuscleGroup.arms,
      'forearms': MuscleGroup.arms,
      'quadriceps': MuscleGroup.legs,
      'adductors': MuscleGroup.legs,
      'abdominals': MuscleGroup.core,
      ' Lats ': MuscleGroup.back,
      'neck': MuscleGroup.other,
      null: MuscleGroup.other,
    };
    cases.forEach((muscle, expected) {
      test('$muscle → ${expected.name}', () {
        expect(ExerciseClassification.muscleGroup(muscle), expected);
      });
    });
  });

  group('trackingType', () {
    final cases = [
      (equipment: 'barbell', force: 'pull', expected: TrackingType.weightReps),
      (
        equipment: 'body only',
        force: 'pull',
        expected: TrackingType.bodyweightReps,
      ),
      (
        equipment: 'Body Only',
        force: null,
        expected: TrackingType.bodyweightReps,
      ),
      (equipment: 'body only', force: 'static', expected: TrackingType.hold),
      (
        equipment: 'exercise ball',
        force: 'static',
        expected: TrackingType.hold,
      ),
      (equipment: null, force: null, expected: TrackingType.weightReps),
    ];
    for (final c in cases) {
      test('${c.equipment} / ${c.force} → ${c.expected.name}', () {
        expect(
          ExerciseClassification.trackingType(
            equipment: c.equipment,
            force: c.force,
          ),
          c.expected,
        );
      });
    }
  });

  group('loadClass', () {
    final cases = <String?, LoadClass>{
      'compound': LoadClass.heavy,
      'Compound': LoadClass.heavy,
      'isolation': LoadClass.light,
      null: LoadClass.light,
    };
    cases.forEach((mechanic, expected) {
      test('$mechanic → ${expected.name}', () {
        expect(ExerciseClassification.loadClass(mechanic), expected);
      });
    });

    test('default rest is 3:00 heavy, 2:00 light', () {
      expect(LoadClass.heavy.defaultRest, const Duration(minutes: 3));
      expect(LoadClass.light.defaultRest, const Duration(minutes: 2));
    });
  });
}
