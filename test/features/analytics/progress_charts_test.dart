import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_tracker/core/db/app_database.dart';
import 'package:gym_tracker/core/platform/platform_providers.dart';
import 'package:gym_tracker/core/theme/app_theme.dart';
import 'package:gym_tracker/features/analytics/domain/chart_data.dart';
import 'package:gym_tracker/features/analytics/domain/training_log.dart';
import 'package:gym_tracker/features/analytics/providers.dart';
import 'package:gym_tracker/features/analytics/ui/progress_screen.dart';
import 'package:gym_tracker/features/exercises/domain/exercise_classification.dart';
import 'package:gym_tracker/features/readiness/domain/readiness.dart';
import 'package:gym_tracker/features/readiness/providers.dart';
import 'package:gym_tracker/features/workout/data/workout_repository.dart';
import 'package:gym_tracker/features/workout/domain/set_rules.dart';
import 'package:gym_tracker/features/workout/providers.dart';
import 'package:material_ui/material_ui.dart';

final now = DateTime(2026, 12, 15, 12);

LogEntry entry(
  String workout,
  DateTime at,
  double kg, {
  String exercise = 'Bench press',
  int reps = 10,
  int n = 0,
}) => LogEntry(
  setId: '$workout-$exercise-$n',
  workoutId: workout,
  startedAt: at,
  exerciseId: exercise,
  exerciseName: exercise,
  type: TrackingType.weightReps,
  group: MuscleGroup.chest,
  values: SetValues(weightKg: kg, reps: reps),
);

/// Twelve workouts over ten weeks with check-ins, plus one left open.
final days = [
  for (final d in [0, 4, 9, 14, 18, 25, 32, 37, 44, 53, 60, 66])
    DateTime(2026, 10, 6 + d, 18),
];
const benchKg = [60, 60, 62.5, 60, 65, 62.5, 65, 67.5, 65, 67.5, 70, 70];
const sleep = [7.0, 6.5, 8.0, 5.5, 8.0, 6.0, 7.5, 8.5, 6.0, 7.5, 8.0, 7.0];
const energy = [3, 3, 4, 2, 5, 2, 4, 5, 2, 4, 4, 3];
const length = [52, 48, 61, 45, 58, 40, 55, 63, 47, 59, 66, 54];

final log = [
  for (final (i, at) in days.indexed) ...[
    for (var n = 0; n < 4 + i; n++)
      entry('w$i', at, benchKg[i].toDouble(), n: n),
    if (i.isEven) entry('w$i', at, 80.0 + i * 2, exercise: 'Squat'),
  ],
];

WorkoutSummary summary(String id, DateTime at, Duration d, Readiness r) =>
    WorkoutSummary(
      workout: Workout(
        id: id,
        startedAt: at,
        finishedAt: at.add(d),
        sleepHours: r.sleepHours,
        energy: r.energy,
        updatedAt: at,
        synced: false,
      ),
      exerciseNames: const ['Bench press'],
      workingSets: 4,
    );

/// Newest first, like the app's history.
final history = [
  summary(
    'open',
    DateTime(2026, 12, 14, 13),
    const Duration(hours: 20),
    const Readiness(),
  ),
  for (final (i, at) in days.indexed.toList().reversed)
    summary(
      'w$i',
      at,
      Duration(minutes: length[i]),
      Readiness(sleepHours: sleep[i], energy: energy[i]),
    ),
];

Bodyweight weight(String day, double kg) =>
    Bodyweight(id: day, day: day, kg: kg, updatedAt: now, synced: false);
final weights = [
  weight('2026-12-14', 71.8),
  weight('2026-12-01', 72.4),
  weight('2026-11-15', 72.9),
  weight('2026-11-02', 73.5),
  weight('2026-10-07', 74),
];

Widget app({
  List<LogEntry>? entries,
  List<WorkoutSummary>? workouts,
  List<Bodyweight>? readings,
}) => ProviderScope(
  overrides: [
    clockProvider.overrideWithValue(() => now),
    trainingLogProvider.overrideWith((ref) => Stream.value(entries ?? log)),
    historyProvider.overrideWith((ref) => Stream.value(workouts ?? history)),
    bodyweightsProvider.overrideWith(
      (ref) => Stream.value(readings ?? weights),
    ),
  ],
  child: MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: AppTheme.dark(),
    home: const ProgressScreen(),
  ),
);

void main() {
  group('NiceScale', () {
    for (final (label, values, fromZero, minStep, min, max, step) in [
      ('kg range', [72.4, 78.1, 83.9], false, 1.0, 70.0, 85.0, 5.0),
      ('all the same', [80.0, 80.0], false, 1.0, 79.0, 81.0, 1.0),
      ('columns start at zero', [48.0, 63.0], true, 5.0, 0.0, 80.0, 20.0),
      ('around zero', [0.0, -3.2, 4.1], false, 1.0, -4.0, 6.0, 2.0),
    ]) {
      test(label, () {
        final s = NiceScale.around(
          values,
          fromZero: fromZero,
          minStep: minStep,
        );
        expect((s.min, s.max, s.step), (min, max, step));
        expect(s.min <= values.reduce((a, b) => a < b ? a : b), isTrue);
        expect(s.max >= values.reduce((a, b) => a > b ? a : b), isTrue);
      });
    }
  });

  test('training days: sets per local day and their level', () {
    final sets = TrainingDays.sets([
      entry('a', DateTime(2026, 12, 14, 7), 60),
      entry('a', DateTime(2026, 12, 14, 7), 60, n: 1),
      entry('b', DateTime(2026, 12, 14, 20), 60),
    ]);
    expect(sets, {DateTime(2026, 12, 14): 3});
    expect(
      [
        for (final n in [0, 1, 9, 10, 19, 20]) TrainingDays.level(n),
      ],
      [0, 1, 1, 2, 2, 3],
    );
  });

  test('a workout left open does not count as a length', () {
    expect(WorkoutLengths.isPlausible(const Duration(minutes: 50)), isTrue);
    expect(WorkoutLengths.isPlausible(const Duration(hours: 4)), isTrue);
    expect(WorkoutLengths.isPlausible(const Duration(hours: 20)), isFalse);
    expect(WorkoutLengths.isPlausible(Duration.zero), isFalse);
  });

  group('ReadinessEffect', () {
    const r = Readiness(sleepHours: 8, energy: 4);

    test('each lift against its own average of the 3 workouts before', () {
      final log = [
        for (final (i, kg) in [60.0, 63.0, 66.0, 69.0, 66.0].indexed)
          entry('w$i', DateTime(2026, 12, 1 + i), kg),
      ];
      final points = ReadinessEffect.points(log, {
        for (var i = 0; i < 5; i++) 'w$i': r,
      });
      // w0 has nothing before it; w4 is 66 against (63 + 66 + 69) / 3.
      expect(points, hasLength(4));
      expect(points.first.change, closeTo(5, 1e-9));
      expect(points.last.change, closeTo(0, 1e-9));
    });

    test('lifts in one workout are averaged', () {
      final points = ReadinessEffect.points(
        [
          entry('a', DateTime(2026, 12, 1), 60),
          entry('a', DateTime(2026, 12, 1), 100, exercise: 'Squat'),
          entry('b', DateTime(2026, 12, 2), 66), // +10 %
          entry('b', DateTime(2026, 12, 2), 98, exercise: 'Squat'), // −2 %
        ],
        {'b': r},
      );
      expect(points.single.change, closeTo(4, 1e-9));
      expect(points.single.readiness, r);
    });

    test('needs a check-in, and still learns from workouts without one', () {
      final log = [
        entry('a', DateTime(2026, 12, 1), 60),
        entry('b', DateTime(2026, 12, 2), 60),
        entry('c', DateTime(2026, 12, 3), 63),
      ];
      final points = ReadinessEffect.points(log, {
        'b': const Readiness(),
        'c': r,
      });
      expect(points.single.change, closeTo(5, 1e-9));
    });

    test('group averages', () {
      final points = [
        for (final (h, c) in [(6.0, -2.0), (6.5, -1.0), (8.0, 3.0)])
          ReadinessPoint(
            at: now,
            readiness: Readiness(sleepHours: h),
            change: c,
          ),
      ];
      expect(
        ReadinessEffect.average(points, (p) => p.readiness.sleepHours! < 7),
        (change: -1.5, count: 2),
      );
      expect(ReadinessEffect.average(points, (p) => false), isNull);
    });
  });

  group('Progress tab', () {
    Future<void> show(WidgetTester tester, Widget app) async {
      tester.view.physicalSize = const Size(412, 760);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(app);
      await tester.pumpAndSettle();
    }

    Future<void> scrollTo(WidgetTester tester, Finder target) async {
      await tester.scrollUntilVisible(
        target,
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
    }

    testWidgets('every chart draws at phone size', (tester) async {
      await show(tester, app());
      expect(
        find.text('12 training days in the last 16 weeks'),
        findsOneWidget,
      );
      await scrollTo(tester, find.text('93.3 kg'));
      expect(find.textContaining('+13.3 kg since 6 Oct'), findsOneWidget);
      await scrollTo(
        tester,
        find.text('Not counted: 1 workout left open for over 4 hours.'),
      );
      expect(find.byType(BarChart), findsOneWidget);
      expect(find.text('54 min'), findsOneWidget, reason: 'the average');
      await scrollTo(tester, find.text('A pattern here is a hint, not proof.'));
      expect(find.byType(ScatterChart), findsWidgets);
      expect(find.text('Under 7 h'), findsOneWidget);
      await scrollTo(tester, find.textContaining('−2.2 kg since 7 Oct'));
      expect(find.byType(LineChart), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('picking another exercise changes the strength chart', (
      tester,
    ) async {
      await show(tester, app());
      await scrollTo(tester, find.text('93.3 kg'));
      await tester.ensureVisible(find.byIcon(Icons.expand_more));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.expand_more));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ListTile, 'Squat'));
      await tester.pumpAndSettle();
      expect(find.text('133.3 kg'), findsOneWidget);
    });

    testWidgets('a vertical drag on a chart still scrolls the page', (
      tester,
    ) async {
      await show(tester, app());
      await scrollTo(tester, find.byType(LineChart));
      final before = tester.getTopLeft(find.byType(LineChart)).dy;
      await tester.drag(find.byType(LineChart), const Offset(0, -120));
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(find.byType(LineChart)).dy,
        lessThan(before - 50),
      );
    });

    testWidgets('too little data says what is missing', (tester) async {
      await show(
        tester,
        app(
          entries: [entry('a', DateTime(2026, 12, 14, 18), 60)],
          workouts: [
            summary(
              'a',
              DateTime(2026, 12, 14, 18),
              const Duration(minutes: 40),
              const Readiness(),
            ),
          ],
          readings: const [],
        ),
      );
      await scrollTo(tester, find.textContaining('another training day draws'));
      await scrollTo(tester, find.text('Shows after two finished workouts.'));
      await scrollTo(tester, find.textContaining('0 so far.'));
      await scrollTo(
        tester,
        find.textContaining('Log your weight on two days'),
      );
      expect(tester.takeException(), isNull);
    });
  });
}
