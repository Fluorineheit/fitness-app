import 'package:flutter_test/flutter_test.dart';
import 'package:gym_tracker/features/analytics/domain/consistency.dart';
import 'package:gym_tracker/features/analytics/domain/records.dart';
import 'package:gym_tracker/features/analytics/domain/training_log.dart';
import 'package:gym_tracker/features/exercises/domain/exercise_classification.dart';
import 'package:gym_tracker/features/workout/domain/set_rules.dart';

const _w = TrackingType.weightReps;
const _bw = TrackingType.bodyweightReps;
const _hold = TrackingType.hold;

const _heaviest = PrKind.heaviest;
const _reps = PrKind.reps;
const _e1rm = PrKind.e1rm;
const _longest = PrKind.longest;

/// A log of one exercise from its workouts' sets; set ids are "workout.set".
List<LogEntry> logOf(
  TrackingType type,
  List<List<SetValues>> workouts, {
  String exercise = 'bench',
}) => [
  for (final (w, sets) in workouts.indexed)
    for (final (s, values) in sets.indexed)
      LogEntry(
        setId: '$w.$s',
        workoutId: 'w$w',
        startedAt: DateTime(2026, 12, 1 + w, 18),
        exerciseId: exercise,
        exerciseName: exercise,
        type: type,
        group: MuscleGroup.chest,
        values: values,
      ),
];

SetValues kg(double w, int r) => SetValues(weightKg: w, reps: r);
SetValues sec(int s) => SetValues(seconds: s);

void main() {
  group('Records.find', () {
    for (final (label, type, workouts, prs) in [
      (
        'the first workout is only the baseline',
        _w,
        [
          [kg(60, 8), kg(65, 8)],
        ],
        <String, Set<PrKind>>{},
      ),
      (
        'more weight: heaviest, and the best e1RM',
        _w,
        [
          [kg(60, 8)],
          [kg(62.5, 8)],
        ],
        {
          '1.0': {_heaviest, _e1rm},
        },
      ),
      (
        'equal sets after it are not PRs again',
        _w,
        [
          [kg(60, 8)],
          [kg(62.5, 8), kg(62.5, 8), kg(62.5, 7)],
        ],
        {
          '1.0': {_heaviest, _e1rm},
        },
      ),
      (
        'heaviest with few reps is not an e1RM PR',
        _w,
        [
          [kg(60, 10)], // 80
          [kg(65, 3)], // 71.5
        ],
        {
          '1.0': {_heaviest},
        },
      ),
      (
        'one more rep at the same weight',
        _w,
        [
          [kg(60, 8)],
          [kg(60, 9)],
        ],
        {
          '1.0': {_reps, _e1rm},
        },
      ),
      (
        'a lighter weight never used before is no rep PR (deload)',
        _w,
        [
          [kg(60, 8)],
          [kg(52.5, 10)],
        ],
        <String, Set<PrKind>>{},
      ),
      (
        'more reps at a light weight, but fewer than at a heavier one',
        _w,
        [
          [kg(40, 6), kg(60, 10)],
          [kg(40, 9)],
        ],
        <String, Set<PrKind>>{},
      ),
      (
        'above 12 reps counts as reps, not as e1RM',
        _w,
        [
          [kg(20, 12)],
          [kg(20, 15)],
        ],
        {
          '1.0': {_reps},
        },
      ),
      (
        'bodyweight: more reps, then added load',
        _bw,
        [
          [kg(0, 8)],
          [kg(0, 9)],
          [kg(2.5, 6)],
        ],
        {
          '1.0': {_reps},
          '2.0': {_heaviest},
        },
      ),
      (
        'bodyweight: less assistance is heavier',
        _bw,
        [
          [kg(-20, 8)],
          [kg(-15, 5)],
        ],
        {
          '1.0': {_heaviest},
        },
      ),
      (
        'working up in one workout marks only the top set',
        _bw,
        [
          [kg(0, 10)],
          [kg(2.5, 10), kg(5, 10), kg(0, 10)],
          [kg(2.5, 10), kg(2.5, 10), kg(17.5, 10)],
        ],
        {
          '1.1': {_heaviest},
          '2.2': {_heaviest},
        },
      ),
      (
        'each kind stays with the set that still holds it',
        _w,
        [
          [kg(60, 8)],
          [kg(60, 10), kg(65, 3)],
        ],
        {
          '1.0': {_reps, _e1rm},
          '1.1': {_heaviest},
        },
      ),
      (
        'more reps at a lighter weight does not take it from a heavier one',
        _w,
        [
          [kg(50, 8), kg(60, 8)],
          [kg(60, 9), kg(50, 10)],
        ],
        {
          '1.0': {_reps, _e1rm},
          '1.1': {_reps},
        },
      ),
      (
        'a PR of an earlier workout stays when it is beaten later',
        _w,
        [
          [kg(60, 8)],
          [kg(62.5, 8)],
          [kg(65, 8)],
        ],
        {
          '1.0': {_heaviest, _e1rm},
          '2.0': {_heaviest, _e1rm},
        },
      ),
      (
        'holds: longer',
        _hold,
        [
          [sec(30)],
          [sec(30), sec(35)],
        ],
        {
          '1.1': {_longest},
        },
      ),
    ]) {
      test(label, () => expect(Records.find(logOf(type, workouts)), prs));
    }
  });

  test('events: one per exercise and workout, newest first', () {
    final log = logOf(_w, [
      [kg(60, 8)],
      [kg(60, 9), kg(62.5, 8)],
      [kg(65, 5)],
    ]);
    final events = Records.events(log, Records.find(log));
    expect([for (final e in events) e.entry.setId], ['2.0', '1.1']);
    expect(events.last.kinds, {_reps, _e1rm, _heaviest});
  });

  test('current: heaviest set and best e1RM, sorted by name', () {
    final records = Records.current([
      ...logOf(_hold, [
        [sec(40), sec(30)],
      ], exercise: 'plank'),
      ...logOf(_w, [
        [kg(60, 10), kg(65, 3), kg(65, 4)],
      ]),
    ]);
    expect([for (final r in records) r.best.exerciseName], ['bench', 'plank']);
    expect(records.first.best.values, kg(65, 4));
    expect(records.first.bestE1rm!.values, kg(60, 10));
    expect(records.first.e1rm, closeTo(80, 1e-9));
    expect(records.last.best.values, sec(40));
    expect(records.last.e1rm, isNull);
  });

  test('trend: two workouts on one day are one point, the best', () {
    LogEntry at(String workout, int hour, double load) => LogEntry(
      setId: workout,
      workoutId: workout,
      startedAt: DateTime(2026, 12, 14, hour),
      exerciseId: 'bench',
      exerciseName: 'bench',
      type: _w,
      group: MuscleGroup.chest,
      values: kg(load, 10),
    );
    final points = Records.trend([at('a', 8, 63), at('b', 9, 60)], 'bench');
    expect(points.single.at, DateTime(2026, 12, 14));
    expect(points.single.e1rm, closeTo(84, 1e-9));
  });

  test('trend: best e1RM per day, sets above 12 reps left out', () {
    final points = Records.trend(
      logOf(_w, [
        [kg(60, 5), kg(60, 10)],
        [kg(40, 15)],
        [kg(63, 10)],
      ]),
      'bench',
    );
    expect([for (final p in points) p.e1rm.round()], [80, 84]);
    expect(points.first.at, DateTime(2026, 12, 1));
  });

  group('WeekStreak', () {
    // Tuesday 15 December 2026; weeks start on the 14th, 7th, 30 Nov…
    final now = DateTime(2026, 12, 15, 12);
    WeekStreak streak(List<DateTime> days) => WeekStreak.of([
      for (final (i, d) in days.indexed)
        LogEntry(
          setId: '$i',
          workoutId: 'w$i',
          startedAt: d,
          exerciseId: 'x',
          exerciseName: 'x',
          type: _w,
          group: MuscleGroup.legs,
          values: kg(60, 8),
        ),
    ], now);

    for (final (label, days, current, best, thisWeek) in [
      ('nothing', <DateTime>[], 0, 0, 0),
      (
        'three weeks in a row',
        [DateTime(2026, 12, 2), DateTime(2026, 12, 13), DateTime(2026, 12, 14)],
        3,
        3,
        1,
      ),
      (
        'not trained yet this week: last week still counts',
        [DateTime(2026, 12, 2), DateTime(2026, 12, 9)],
        2,
        2,
        0,
      ),
      (
        'a missed week starts over, the best stays',
        [
          DateTime(2026, 11, 3),
          DateTime(2026, 11, 10),
          DateTime(2026, 11, 17),
          DateTime(2026, 12, 14),
          DateTime(2026, 12, 15),
        ],
        1,
        3,
        2,
      ),
      ('too long ago', [DateTime(2026, 11, 30)], 0, 1, 0),
    ]) {
      test(label, () {
        final s = streak(days);
        expect((s.current, s.best, s.thisWeek), (current, best, thisWeek));
      });
    }

    test('weeks run across a new year, Sunday belongs to the old week', () {
      expect(Weeks.of(DateTime(2027, 1, 3, 23, 59)), DateTime(2026, 12, 28));
      expect(Weeks.shift(DateTime(2026, 12, 28), 1), DateTime(2027, 1, 4));
    });
  });

  test('hard sets per group in one week, without stretches and cardio', () {
    LogEntry e(MuscleGroup group, DateTime at, [String? category]) => LogEntry(
      setId: '$group$at$category',
      workoutId: 'w$at',
      startedAt: at,
      exerciseId: 'x',
      exerciseName: 'x',
      type: _w,
      group: group,
      values: kg(60, 8),
      category: category,
    );
    final monday = DateTime(2026, 12, 14);
    final counts = HardSets.inWeek([
      e(MuscleGroup.chest, DateTime(2026, 12, 13, 23)), // the week before
      e(MuscleGroup.chest, DateTime(2026, 12, 14, 7), 'strength'),
      e(MuscleGroup.legs, DateTime(2026, 12, 15), 'strength'),
      e(MuscleGroup.legs, DateTime(2026, 12, 20, 22)), // custom: no category
      e(MuscleGroup.legs, DateTime(2026, 12, 15), 'stretching'),
      e(MuscleGroup.legs, DateTime(2026, 12, 15), 'cardio'),
    ], monday);
    expect(counts, {MuscleGroup.legs: 2, MuscleGroup.chest: 1});
    expect(counts.keys.first, MuscleGroup.legs, reason: 'most first');
  });
}
