import 'package:flutter_test/flutter_test.dart';
import 'package:gym_tracker/features/exercises/domain/exercise_classification.dart';
import 'package:gym_tracker/features/workout/domain/progression.dart';
import 'package:gym_tracker/features/workout/domain/set_rules.dart';

const _w = TrackingType.weightReps;
const _bw = TrackingType.bodyweightReps;
const _hold = TrackingType.hold;
const _heavy = TargetRange(6, 10);
const _rest = Duration(minutes: 3);

/// A set of [reps] at [kg]; [rest] = seconds rested before it.
LoggedSet s(double kg, int reps, {int? rest, int? rir}) => LoggedSet(
  SetValues(weightKg: kg, reps: reps),
  restBeforeSeconds: rest,
  rir: rir,
);

LoggedSet hold(int seconds) => LoggedSet(SetValues(seconds: seconds));

PastSession session(List<LoggedSet> sets, {TargetRange? target = _heavy}) =>
    PastSession(sets, target: target);

void main() {
  group('Epley', () {
    test('100 kg × 5 → 116.7', () {
      expect(Epley.e1rm(100, 5), closeTo(116.67, 0.01));
    });
    test('reps in reserve count as reps: 60 × 10 @ 2 RIR → 84', () {
      expect(Epley.e1rm(60, 10, rir: 2), closeTo(84, 1e-9));
    });
    test('repsAt is the inverse', () {
      expect(Epley.repsAt(Epley.e1rm(80, 7), 80), closeTo(7, 1e-9));
    });
  });

  group('RpeCap.maxLoad', () {
    for (final (e1rm, reps, max) in [
      (84.0, 6, 66.32),
      (84.0, 10, 60.0),
      // Fewer than 5 reps is planned as 5.
      (84.0, 3, 68.11),
      (84.0, 5, 68.11),
    ]) {
      test('e1RM $e1rm, $reps reps → ≤ $max kg', () {
        expect(RpeCap.maxLoad(e1rm, reps), closeTo(max, 0.01));
      });
    }
  });

  group('RirEstimate.of', () {
    for (final (label, set, previous, rir) in [
      ('2 reps short of the e1RM', s(60, 8).values, 80.0, 2),
      ('more reps than predicted → 0', s(60, 12).values, 80.0, 0),
      ('capped at 5', s(40, 5).values, 80.0, 5),
      ('no earlier e1RM', s(60, 8).values, null, null),
      ('no load', s(0, 8).values, 80.0, null),
    ]) {
      test(label, () {
        expect(RirEstimate.of(set, previousE1rm: previous), rir);
      });
    }
  });

  group('Progression.judge (6–10 reps, 3:00 rest)', () {
    for (final (label, set, result) in [
      ('top of the range', s(60, 10), SetResult.hit),
      ('above the top', s(60, 11), SetResult.hit),
      ('within the range', s(60, 8), SetResult.inRange),
      ('bottom of the range', s(60, 6), SetResult.inRange),
      ('below the bottom', s(60, 5, rest: 180), SetResult.miss),
      // 70 % of 3:00 = 126 s.
      ('below after a short rest', s(60, 5, rest: 100), SetResult.excused),
      ('in range after a short rest', s(60, 8, rest: 100), SetResult.excused),
      ('top after a short rest', s(60, 10, rest: 100), SetResult.hit),
      ('below after exactly 70 %', s(60, 5, rest: 126), SetResult.miss),
    ]) {
      test(label, () {
        expect(Progression.judge(set, _w, _heavy, _rest), result);
      });
    }

    test('holds are judged by seconds', () {
      const target = TargetRange(20, 40);
      expect(Progression.judge(hold(40), _hold, target, _rest), SetResult.hit);
      expect(Progression.judge(hold(15), _hold, target, _rest), SetResult.miss);
    });
  });

  group('Progression.outcome', () {
    for (final (label, sets, outcome) in [
      (
        'every set at the top',
        [s(60, 10), s(60, 10), s(60, 10)],
        SessionOutcome.hit,
      ),
      (
        'a short-rested set does not block',
        [s(60, 10), s(60, 10), s(60, 8, rest: 90)],
        SessionOutcome.hit,
      ),
      ('one set below the top', [s(60, 10), s(60, 9)], SessionOutcome.holding),
      (
        'one set below the bottom',
        [s(60, 10), s(60, 5)],
        SessionOutcome.missed,
      ),
      (
        'a short-rested miss is not a miss',
        [s(60, 8), s(60, 5, rest: 60)],
        SessionOutcome.holding,
      ),
    ]) {
      test(label, () {
        expect(Progression.outcome(session(sets), _w, _rest), outcome);
      });
    }

    test('null without sets or a target', () {
      expect(Progression.outcome(session([]), _w, _rest), isNull);
      expect(
        Progression.outcome(session([s(60, 10)], target: null), _w, _rest),
        isNull,
      );
    });

    test('a session without a target uses the fallback', () {
      expect(
        Progression.outcome(
          session([s(60, 10)], target: null),
          _w,
          _rest,
          fallbackTarget: _heavy,
        ),
        SessionOutcome.hit,
      );
    });
  });

  group('Progression.e1rm', () {
    test('best set, with its RIR', () {
      final e = Progression.e1rm(
        session([s(60, 10), s(60, 9), s(60, 8, rir: 2)]),
      );
      expect(e, closeTo(Epley.e1rm(60, 10), 1e-9));
    });

    test('RIR is estimated from the previous e1RM', () {
      final e = Progression.e1rm(session([s(60, 8)]), previousE1rm: 80);
      expect(e, closeTo(Epley.e1rm(60, 8, rir: 2), 1e-9));
    });

    test('sets above 12 reps are left out', () {
      expect(Progression.e1rm(session([s(20, 15)])), isNull);
    });
  });

  group('Progression.suggest', () {
    Suggestion suggest(
      List<PastSession> history, {
      TrackingType type = _w,
      TargetRange? target = _heavy,
      double step = 2.5,
      double minLoad = 2.5,
      bool next = false,
    }) => Progression.suggest(
      type: type,
      history: history,
      targetRest: _rest,
      step: step,
      target: target,
      minLoad: minLoad,
      hasNextVariation: next,
    );

    SetValues kg(double w, int r) => SetValues(weightKg: w, reps: r);

    test('nothing to go on', () {
      expect(suggest([]), Suggestion.none);
      expect(
        suggest([
          session([s(60, 10)]),
        ], target: null),
        Suggestion.none,
      );
    });

    test('every set at the top → +1 increment, reps to the bottom', () {
      expect(
        suggest([
          session([s(60, 10), s(60, 10), s(60, 10)]),
        ]),
        Suggestion(SuggestionKind.addLoad, values: kg(62.5, 6), from: 60),
      );
    });

    test('progresses from the last set\'s load', () {
      expect(
        suggest([
          session([s(57.5, 10), s(60, 10), s(60, 10)]),
        ]).values,
        kg(62.5, 6),
      );
    });

    test('not every set at the top → same load', () {
      expect(
        suggest([
          session([s(60, 10), s(60, 9), s(60, 8)]),
        ]),
        const Suggestion(SuggestionKind.repeat),
      );
    });

    test('dumbbell step and a light range', () {
      expect(
        suggest(
          [
            session([s(12, 15), s(12, 15)], target: const TargetRange(10, 15)),
          ],
          target: const TargetRange(10, 15),
          step: 2,
        ).values,
        kg(14, 10),
      );
    });

    test('the last session is judged by its own target', () {
      expect(
        suggest([
          session([s(60, 10), s(60, 10)], target: const TargetRange(8, 12)),
        ]).kind,
        SuggestionKind.repeat,
      );
    });

    test('a session added without a target uses today\'s', () {
      expect(
        suggest([
          session([s(60, 10), s(60, 10)], target: null),
        ]).kind,
        SuggestionKind.addLoad,
      );
    });

    group('RPE 8 cap', () {
      test('+2.5 kg on 20 kg × 10 at failure is too much', () {
        // e1RM 26.7 → at most 21.1 kg for 6 reps.
        expect(
          suggest([
            session([s(20, 10), s(20, 10), s(20, 10, rir: 0)]),
          ]),
          const Suggestion(SuggestionKind.capped, from: 20),
        );
      });

      test('reps in reserve lift the cap', () {
        // e1RM 30 → at most 23.7 kg for 6 reps.
        expect(
          suggest([
            session([s(20, 10), s(20, 10), s(20, 10, rir: 5)]),
          ]).values,
          kg(22.5, 6),
        );
      });

      test('no cap without an e1RM (sets above 12 reps)', () {
        expect(
          suggest([
            session([s(20, 15)], target: const TargetRange(10, 15)),
          ], target: const TargetRange(10, 15)).kind,
          SuggestionKind.addLoad,
        );
      });
    });

    group('deload', () {
      final miss = session([s(60, 6), s(60, 5), s(60, 4)]);
      final ok = session([s(60, 8), s(60, 7), s(60, 6)]);

      test('two misses in a row → −10 %, rounded down to a step', () {
        expect(
          suggest([miss, miss]),
          Suggestion(SuggestionKind.deload, values: kg(52.5, 6), from: 60),
        );
      });

      test('one miss → same load', () {
        expect(suggest([miss, ok]).kind, SuggestionKind.repeat);
        expect(suggest([miss]).kind, SuggestionKind.repeat);
      });

      test('a short-rested miss does not count', () {
        final short = session([s(60, 6), s(60, 5, rest: 60), s(60, 6)]);
        expect(suggest([short, miss]).kind, SuggestionKind.repeat);
      });

      test('never below the lightest load', () {
        final light = session([s(2.5, 4), s(2.5, 4)]);
        expect(suggest([light, light]).kind, SuggestionKind.repeat);
      });
    });

    group('bodyweight', () {
      const target = TargetRange(8, 12);
      PastSession bw(double kg, int reps) =>
          session([s(kg, reps), s(kg, reps)], target: target);
      Suggestion suggestBw(List<PastSession> h, {bool next = false}) =>
          suggest(h, type: _bw, target: target, minLoad: 0, next: next);

      test('top → add 2.5 kg', () {
        expect(suggestBw([bw(0, 12)]).values, kg(2.5, 8));
      });
      test('assisted top → 2.5 kg less help', () {
        expect(suggestBw([bw(-20, 12)]).values, kg(-17.5, 8));
      });
      test('top of a variation with a harder one → next variation', () {
        expect(
          suggestBw([bw(0, 12)], next: true),
          const Suggestion(SuggestionKind.nextVariation),
        );
      });
      test('two misses with added load → one step less', () {
        expect(suggestBw([bw(5, 6), bw(5, 6)]).values, kg(2.5, 8));
      });
      test('two misses without added load → same', () {
        expect(suggestBw([bw(0, 6), bw(0, 6)]).kind, SuggestionKind.repeat);
      });
    });

    group('holds', () {
      const target = TargetRange(20, 40);
      Suggestion suggestHold(List<PastSession> h, {bool next = false}) =>
          suggest(h, type: _hold, target: target, minLoad: 0, next: next);

      test('top of a variation with a harder one → next variation', () {
        expect(
          suggestHold([
            session([hold(40), hold(40)], target: target),
          ], next: true).kind,
          SuggestionKind.nextVariation,
        );
      });
      test('top without a harder variation → same', () {
        expect(
          suggestHold([
            session([hold(40), hold(40)], target: target),
          ]).kind,
          SuggestionKind.repeat,
        );
      });
      test('no deload for holds', () {
        final miss = session([hold(10)], target: target);
        expect(suggestHold([miss, miss]).kind, SuggestionKind.repeat);
      });
    });
  });

  group('SuggestionText.of', () {
    SetValues kg(double w, int r) => SetValues(weightKg: w, reps: r);
    for (final (label, suggestion, type, target, text) in [
      ('none', Suggestion.none, _w, _heavy, null),
      (
        'repeat',
        const Suggestion(SuggestionKind.repeat),
        _w,
        _heavy,
        'Same load as last time: aim for 10 reps on every set',
      ),
      (
        'repeat a hold',
        const Suggestion(SuggestionKind.repeat),
        _hold,
        const TargetRange(20, 40),
        'Aim for 40 s on every set',
      ),
      (
        'more weight',
        Suggestion(SuggestionKind.addLoad, values: kg(62.5, 6), from: 60),
        _w,
        _heavy,
        'Every set hit 10 last time: now 62.5 kg × 6',
      ),
      (
        'less assistance',
        Suggestion(SuggestionKind.addLoad, values: kg(-17.5, 8), from: -20),
        _bw,
        const TargetRange(8, 12),
        'Every set hit 12 last time: now Assist 17.5 kg × 8',
      ),
      (
        'deload',
        Suggestion(SuggestionKind.deload, values: kg(52.5, 6), from: 60),
        _w,
        _heavy,
        'Reps missed two sessions in a row: deload to 52.5 kg × 6',
      ),
      (
        'capped',
        const Suggestion(SuggestionKind.capped, from: 20),
        _w,
        _heavy,
        'Every set hit 10, but +2.5 kg would be above RPE 8: stay at 20 kg',
      ),
      (
        'next variation',
        const Suggestion(SuggestionKind.nextVariation),
        _hold,
        const TargetRange(20, 40),
        'Every set hit 40 s last time: ready for Tuck L-sit',
      ),
    ]) {
      test(label, () {
        expect(
          SuggestionText.of(
            suggestion,
            type: type,
            target: target,
            step: 2.5,
            nextName: 'Tuck L-sit',
          ),
          text,
        );
      });
    }
  });
}
