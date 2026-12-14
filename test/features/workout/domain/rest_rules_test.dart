import 'package:flutter_test/flutter_test.dart';
import 'package:gym_tracker/features/exercises/domain/exercise_classification.dart';
import 'package:gym_tracker/features/workout/domain/rest_rules.dart';
import 'package:gym_tracker/features/workout/domain/set_rules.dart';

void main() {
  final t0 = DateTime.utc(2026, 12, 1, 18);
  DateTime at(int seconds) => t0.add(Duration(seconds: seconds));
  final rest = RestPeriod.start('s1', t0, const Duration(minutes: 3));

  group('RestRules.target', () {
    for (final (loadClass, kind, minutes) in [
      (LoadClass.heavy, SetKind.working, 3),
      (LoadClass.light, SetKind.working, 2),
      (LoadClass.heavy, SetKind.warmup, 1),
      (LoadClass.light, SetKind.warmup, 1),
    ]) {
      test('${loadClass.name} ${kind.name} → $minutes min', () {
        expect(RestRules.target(loadClass, kind), Duration(minutes: minutes));
      });
    }
  });

  group('remaining and progress', () {
    for (final (second, left, progress) in [
      (0, 180, 0.0),
      (90, 90, 0.5),
      (180, 0, 1.0),
      (400, 0, 1.0),
    ]) {
      test('after ${second}s: ${left}s left', () {
        expect(rest.remaining(at(second)), Duration(seconds: left));
        expect(rest.progress(at(second)), progress);
        expect(rest.isOver(at(second)), left == 0);
      });
    }
  });

  group('shift', () {
    test('+30 and −30 move the end', () {
      expect(rest.shift(RestRules.step).length, const Duration(seconds: 210));
      expect(rest.shift(-RestRules.step).length, const Duration(seconds: 150));
    });
    test('never before the start', () {
      final short = RestPeriod.start('s1', t0, const Duration(seconds: 20));
      expect(short.shift(-RestRules.step).endsAt, t0);
      expect(short.shift(-RestRules.step).isOver(t0), isTrue);
    });
  });

  group('restedSeconds', () {
    for (final (endedAt, rested) in [(75, 75), (180, 180), (900, 180)]) {
      test('ended at ${endedAt}s → $rested s', () {
        expect(rest.restedSeconds(at(endedAt)), rested);
      });
    }
    test('extended rest counts the added time', () {
      expect(rest.shift(RestRules.step).restedSeconds(at(600)), 210);
    });
  });

  test('survives a JSON round trip', () {
    expect(RestPeriod.fromJson(rest.toJson()), rest);
    expect(RestPeriod.fromJson({'setId': 1}), isNull);
  });
}
