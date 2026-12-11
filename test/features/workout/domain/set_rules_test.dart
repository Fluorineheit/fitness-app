import 'package:flutter_test/flutter_test.dart';
import 'package:gym_tracker/features/exercises/domain/exercise_classification.dart';
import 'package:gym_tracker/features/workout/domain/set_rules.dart';

const _w = TrackingType.weightReps;
const _bw = TrackingType.bodyweightReps;
const _hold = TrackingType.hold;

SetValues kg(double w, int r) => SetValues(weightKg: w, reps: r);

void main() {
  group('SetFormat.weight', () {
    for (final (kg, text) in [
      (60.0, '60'),
      (62.5, '62.5'),
      (2.25, '2.25'),
      (0.0, '0'),
      (-20.0, '-20'),
    ]) {
      test('$kg → $text', () => expect(SetFormat.weight(kg), text));
    }
  });

  group('SetFormat.one', () {
    for (final (type, values, text) in [
      (_w, kg(60, 8), '60 kg × 8'),
      (_bw, kg(0, 10), 'BW × 10'),
      (_bw, kg(10, 8), 'BW +10 kg × 8'),
      (_bw, kg(-20, 6), 'Assist 20 kg × 6'),
      (_hold, const SetValues(seconds: 45), '45 s'),
    ]) {
      test(text, () => expect(SetFormat.one(type, values), text));
    }
  });

  group('SetFormat.summary', () {
    for (final (type, sets, text) in [
      (_w, <SetValues>[], ''),
      (_w, [kg(60, 8), kg(60, 8), kg(60, 7)], '60 kg × 8, 8, 7'),
      (_w, [kg(60, 8), kg(62.5, 6), kg(62.5, 5)], '60 kg × 8 · 62.5 kg × 6, 5'),
      (_bw, [kg(0, 12), kg(0, 10)], 'BW × 12, 10'),
      (
        _hold,
        [const SetValues(seconds: 30), const SetValues(seconds: 25)],
        '30, 25 s',
      ),
    ]) {
      test(
        text.isEmpty ? 'empty' : text,
        () => expect(SetFormat.summary(type, sets), text),
      );
    }
  });

  group('SetFormat.duration', () {
    for (final (d, text) in [
      (const Duration(seconds: 5), '0:05'),
      (const Duration(minutes: 42, seconds: 10), '42:10'),
      (const Duration(hours: 1, minutes: 5, seconds: 3), '1:05:03'),
    ]) {
      test(text, () => expect(SetFormat.duration(d), text));
    }
  });

  group('LoadStep.forEquipment', () {
    for (final (equipment, step) in [
      ('barbell', 2.5),
      ('Dumbbell', 2.0),
      ('machine', 5.0),
      ('cable', 5.0),
      ('kettlebells', 4.0),
      ('body only', 2.5),
      (null, 2.5),
    ]) {
      test(
        '$equipment → $step',
        () => expect(LoadStep.forEquipment(equipment), step),
      );
    }
  });

  group('SetValues.adjust', () {
    test('a loaded lift keeps at least one load step and one rep', () {
      expect(
        kg(2.5, 1).adjust(_w, weightDelta: -2.5, repsDelta: -1, minLoad: 2.5),
        kg(2.5, 1),
      );
      expect(const SetValues().adjust(_w, minLoad: 5), kg(5, 1));
    });
    test('bodyweight may have nothing added, but still needs a rep', () {
      expect(kg(0, 1).adjust(_bw, repsDelta: -1), kg(0, 1));
    });
    test('bodyweight load can go negative (assisted)', () {
      expect(kg(0, 8).adjust(_bw, weightDelta: -2.5), kg(-2.5, 8));
    });
    test('repeated decimal steps stay exact', () {
      var v = kg(0, 5);
      for (var i = 0; i < 10; i++) {
        v = v.adjust(_w, weightDelta: 2.5);
      }
      expect(v.weightKg, 25);
    });
    test('hold keeps only seconds, at least 5', () {
      expect(
        const SetValues(seconds: 8).adjust(_hold, secondsDelta: -5),
        const SetValues(seconds: 5),
      );
    });
  });

  group('SetPrefill', () {
    final last = [kg(60, 8), kg(60, 7)];

    test('previous set in this session wins', () {
      expect(
        SetPrefill.forNewSet(
          type: _w,
          kind: SetKind.working,
          index: 0,
          lastSession: last,
          previousInSession: kg(70, 5),
        ),
        kg(70, 5),
      );
    });
    test('else the same set last session', () {
      expect(
        SetPrefill.forNewSet(
          type: _w,
          kind: SetKind.working,
          index: 1,
          lastSession: last,
        ),
        kg(60, 7),
      );
    });
    test('past the end of last session repeats its last set', () {
      expect(
        SetPrefill.forNewSet(
          type: _w,
          kind: SetKind.working,
          index: 4,
          lastSession: last,
        ),
        kg(60, 7),
      );
    });
    for (final (type, kind, equipment, values) in [
      (_w, SetKind.working, 'barbell', kg(20, 8)),
      (_w, SetKind.warmup, 'dumbbell', kg(10, 10)),
      (_bw, SetKind.working, 'body only', kg(0, 8)),
      (_hold, SetKind.working, null, const SetValues(seconds: 30)),
    ]) {
      test('defaults: ${type.name} ${kind.name} $equipment', () {
        expect(
          SetPrefill.forNewSet(
            type: type,
            kind: kind,
            index: 0,
            lastSession: const [],
            equipment: equipment,
          ),
          values,
        );
      });
    }
    test('an old 0 kg × 0 set is raised to the minimum when copied', () {
      expect(
        SetPrefill.forNewSet(
          type: _w,
          kind: SetKind.working,
          index: 0,
          lastSession: [kg(0, 0)],
          equipment: 'barbell',
        ),
        kg(2.5, 1),
      );
    });
    test('initial working sets: as many as last time, else 3', () {
      expect(SetPrefill.initialWorkingSets(0), 3);
      expect(SetPrefill.initialWorkingSets(5), 5);
    });
  });
}
