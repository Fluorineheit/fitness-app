import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_tracker/core/db/app_database.dart';
import 'package:gym_tracker/core/platform/platform_providers.dart';
import 'package:gym_tracker/core/theme/app_theme.dart';
import 'package:gym_tracker/features/analytics/domain/records.dart';
import 'package:gym_tracker/features/analytics/domain/training_log.dart';
import 'package:gym_tracker/features/analytics/providers.dart';
import 'package:gym_tracker/features/analytics/ui/progress_screen.dart';
import 'package:gym_tracker/features/exercises/domain/exercise_classification.dart';
import 'package:gym_tracker/features/history/ui/history_screen.dart';
import 'package:gym_tracker/features/readiness/providers.dart';
import 'package:gym_tracker/features/workout/data/workout_repository.dart';
import 'package:gym_tracker/features/workout/domain/set_rules.dart';
import 'package:gym_tracker/features/workout/providers.dart';
import 'package:gym_tracker/features/workout/ui/set_widgets.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final now = DateTime(2026, 12, 15, 12);

  LogEntry entry(String workout, DateTime at, double kg, int reps) => LogEntry(
    setId: '$workout-$kg-$reps',
    workoutId: workout,
    startedAt: at,
    exerciseId: 'bench',
    exerciseName: 'Barbell Bench Press - Medium Grip',
    type: TrackingType.weightReps,
    group: MuscleGroup.chest,
    values: SetValues(weightKg: kg, reps: reps),
  );
  final log = [
    entry('a', DateTime(2026, 12, 8, 18), 60, 8),
    entry('a', DateTime(2026, 12, 8, 18), 60, 7),
    entry('b', DateTime(2026, 12, 14, 18), 62.5, 8),
  ];

  Future<void> show(
    WidgetTester tester,
    Widget home, {
    List<LogEntry> entries = const [],
    List<WorkoutSummary> history = const [],
  }) async {
    tester.view.physicalSize = const Size(412, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          clockProvider.overrideWithValue(() => now),
          trainingLogProvider.overrideWith((ref) => Stream.value(entries)),
          historyProvider.overrideWith((ref) => Stream.value(history)),
          bodyweightsProvider.overrideWith((ref) => Stream.value(const [])),
        ],
        child: MaterialApp(theme: AppTheme.dark(), home: home),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('streak, weekly sets, PRs and the records list', (tester) async {
    await show(tester, const ProgressScreen(), entries: log);
    expect(find.text('2 weeks'), findsOneWidget);
    expect(
      find.text('1 workout this week · best streak 2 weeks'),
      findsOneWidget,
    );
    Future<void> scrollTo(Finder target) async {
      await tester.scrollUntilVisible(
        target,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
    }

    await scrollTo(find.text('Chest'));
    expect(find.text('last week 2'), findsOneWidget);
    await scrollTo(find.text('62.5 kg × 8 · Heaviest, Best e1RM'));
    expect(tester.takeException(), isNull);

    await scrollTo(find.text('All records'));
    await tester.ensureVisible(find.text('All records'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All records'));
    await tester.pumpAndSettle();
    expect(find.text('79 kg'), findsOneWidget);
    expect(find.textContaining('62.5 kg × 8 · Mon 14 Dec'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('nothing logged yet', (tester) async {
    await show(tester, const ProgressScreen());
    expect(find.text('Log a workout to see your progress'), findsOneWidget);
  });

  testWidgets('History says how many PRs a workout had', (tester) async {
    WorkoutSummary summary(String id, DateTime at) => WorkoutSummary(
      workout: Workout(
        id: id,
        startedAt: at,
        finishedAt: at.add(const Duration(minutes: 45)),
        updatedAt: at,
        synced: false,
      ),
      exerciseNames: const ['Bench'],
      workingSets: 1,
    );
    await show(
      tester,
      const HistoryScreen(),
      entries: log,
      history: [
        summary('b', DateTime(2026, 12, 14, 18)),
        summary('a', DateTime(2026, 12, 8, 18)),
      ],
    );
    expect(find.textContaining('1 PR', findRichText: true), findsOneWidget);
  });

  testWidgets('a full set row with a PR badge fits a phone card', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(412, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: SetRow(
              label: '3',
              type: TrackingType.bodyweightReps,
              prs: const {PrKind.heaviest, PrKind.reps},
              set: WorkoutSet(
                id: 's',
                workoutExerciseId: 'e',
                position: 0,
                kind: SetKind.working,
                weightKg: -17.5,
                reps: 12,
                rir: 5,
                restSeconds: 180,
                completedAt: now,
                updatedAt: now,
                synced: false,
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.text('PR'), findsOneWidget);
    expect(find.byTooltip('PR: Heaviest, Most reps'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
