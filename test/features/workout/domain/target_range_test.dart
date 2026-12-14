import 'package:flutter_test/flutter_test.dart';
import 'package:gym_tracker/features/exercises/domain/exercise_classification.dart';
import 'package:gym_tracker/features/workout/domain/set_rules.dart';

void main() {
  const reps = TrackingType.weightReps;
  const hold = TrackingType.hold;

  group('defaults', () {
    for (final (type, load, want) in [
      (reps, LoadClass.heavy, const TargetRange(6, 10)),
      (reps, LoadClass.light, const TargetRange(10, 15)),
      (TrackingType.bodyweightReps, LoadClass.heavy, const TargetRange(6, 10)),
      (hold, LoadClass.heavy, const TargetRange(20, 40)),
      (hold, LoadClass.light, const TargetRange(20, 40)),
    ]) {
      test('${type.name} ${load.name} → $want', () {
        expect(TargetRange.defaults(type, load), want);
      });
    }
  });

  group('adjust', () {
    for (final (name, start, type, minDelta, maxDelta, want) in [
      ('raises the low end', (8, 12), reps, 1, 0, (9, 12)),
      ('low end past the top drags it up', (8, 8), reps, 1, 0, (9, 9)),
      ('top end below the low drags it down', (8, 8), reps, 0, -1, (7, 7)),
      ('reps never below 1', (1, 5), reps, -1, 0, (1, 5)),
      ('reps capped at 50', (40, 50), reps, 0, 1, (40, 50)),
      ('holds never below 5 s', (5, 20), hold, -5, 0, (5, 20)),
      ('holds capped at 600 s', (60, 600), hold, 0, 5, (60, 600)),
      ('typed low end above top', (8, 12), reps, 12, 0, (20, 20)),
    ]) {
      test(name, () {
        expect(
          TargetRange(
            start.$1,
            start.$2,
          ).adjust(type, minDelta: minDelta, maxDelta: maxDelta),
          TargetRange(want.$1, want.$2),
        );
      });
    }
  });

  test('step is 1 rep or 5 s', () {
    expect(TargetRange.step(reps), 1);
    expect(TargetRange.step(hold), 5);
  });

  test('format', () {
    expect(const TargetRange(8, 12).format(reps), '8–12 reps');
    expect(const TargetRange(5, 5).format(reps), '5 reps');
    expect(const TargetRange(20, 40).format(hold), '20–40 s');
  });
}
