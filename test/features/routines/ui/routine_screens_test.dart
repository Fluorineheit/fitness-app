import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_tracker/core/db/app_database.dart';
import 'package:gym_tracker/core/theme/app_theme.dart';
import 'package:gym_tracker/features/exercises/domain/exercise_classification.dart';
import 'package:gym_tracker/features/exercises/ui/exercise_thumb.dart';
import 'package:gym_tracker/features/reminders/domain/reminder_rules.dart';
import 'package:gym_tracker/features/reminders/providers.dart';
import 'package:gym_tracker/features/routines/data/routine_repository.dart';
import 'package:gym_tracker/features/routines/providers.dart';
import 'package:gym_tracker/features/routines/ui/routine_editor_screen.dart';
import 'package:gym_tracker/features/routines/ui/routines_screen.dart';
import 'package:gym_tracker/features/workout/providers.dart';
import 'package:gym_tracker/features/workout/ui/home_screen.dart';
import 'package:material_ui/material_ui.dart';

/// Renders the routine screens at phone size (412 × 760), so layout
/// overflows fail the test. Data comes from memory, not a database.
void main() {
  final t = DateTime.utc(2026, 12, 14, 9);

  Routine routine(String id, String name, int position) => Routine(
    id: id,
    name: name,
    position: position,
    updatedAt: t,
    synced: false,
  );

  RoutineItem item(
    String name,
    TrackingType type,
    int sets,
    int min,
    int max, {
    int warmups = 0,
  }) => RoutineItem(
    entry: RoutineExercise(
      id: 'i-$name',
      routineId: 'push',
      exerciseId: name,
      position: 0,
      workingSets: sets,
      warmupSets: warmups,
      targetMin: min,
      targetMax: max,
      updatedAt: t,
      synced: false,
    ),
    exercise: Exercise(
      id: name,
      source: ExerciseSource.dataset,
      name: name,
      trackingType: type,
      loadClass: LoadClass.heavy,
      muscleGroup: MuscleGroup.other,
      primaryMuscles: const [],
      secondaryMuscles: const [],
      instructions: const [],
      images: const [],
      updatedAt: t,
      synced: true,
    ),
  );

  final push = RoutineView(
    routine: routine('push', 'Push A', 0),
    items: [
      item(
        'Barbell Bench Press - Medium Grip',
        TrackingType.weightReps,
        3,
        6,
        10,
        warmups: 2,
      ),
      item('Dips - Triceps Version', TrackingType.bodyweightReps, 3, 8, 12),
      item('Tuck L-sit', TrackingType.hold, 3, 20, 40),
    ],
  );

  Future<void> pump(WidgetTester tester, Widget home) async {
    tester.view.physicalSize = const Size(412, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          routineRepositoryProvider.overrideWithValue(RoutineRepository(db)),
          routinesProvider.overrideWith(
            (ref) => Stream.value([
              RoutineSummary(
                routine: push.routine,
                exerciseNames: [for (final i in push.items) i.exercise.name],
              ),
              RoutineSummary(
                routine: routine('pull', 'Pull A', 1),
                exerciseNames: const [],
              ),
            ]),
          ),
          routineProvider('push').overrideWith((ref) => Stream.value(push)),
          activeWorkoutProvider.overrideWith((ref) => Stream.value(null)),
          reminderSettingsProvider.overrideWith(
            (ref) => Stream.value(
              const ReminderSettings(days: {1, 3, 5}, hour: 7, minute: 30),
            ),
          ),
          rotationProvider.overrideWith(
            (ref) => Stream.value(
              RotationView(
                next: RoutineSummary(
                  routine: push.routine,
                  exerciseNames: [for (final i in push.items) i.exercise.name],
                ),
                then: RoutineSummary(
                  routine: routine('pull', 'Pull A', 1),
                  exerciseNames: const [],
                ),
              ),
            ),
          ),
        ],
        child: MaterialApp(theme: AppTheme.dark(), home: home),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  }

  testWidgets('routines list shows the rotation order', (tester) async {
    await pump(tester, const RoutinesScreen());
    expect(find.text('1'), findsOneWidget);
    expect(find.text('Push A'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(find.text('No exercises yet'), findsOneWidget);
    expect(find.text('New routine'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('routine editor lists targets and opens the target sheet', (
    tester,
  ) async {
    await pump(tester, const RoutineEditorScreen(routineId: 'push'));
    expect(find.text('Push A'), findsOneWidget);
    expect(find.text('3 × 6–10 reps · 2 warm-ups'), findsOneWidget);
    expect(find.text('3 × 8–12 reps'), findsOneWidget);
    expect(find.text('3 × 20–40 s'), findsOneWidget);
    expect(find.text('Add exercise'), findsOneWidget);
    expect(find.byType(ExerciseThumb), findsNWidgets(3));
    expect(
      find.byIcon(Icons.timer_outlined),
      findsOneWidget,
      reason: 'no photo: icon for the tracking type',
    );

    await tester.tap(find.text('Tuck L-sit'));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Hold time per set'), findsOneWidget);
    expect(find.text('lowest seconds'), findsOneWidget);
    expect(find.text('highest seconds'), findsOneWidget);
    expect(find.text('Remove from routine'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('home offers the next routine, skip and an empty workout', (
    tester,
  ) async {
    await pump(tester, const HomeScreen());
    expect(find.text('Next'), findsOneWidget);
    expect(find.text('Start Push A'), findsOneWidget);
    expect(find.text('Skip to Pull A'), findsOneWidget);
    expect(find.text('Choose routine…'), findsOneWidget);
    expect(find.text('2 in rotation: Push A → Pull A'), findsOneWidget);
    expect(find.text('Mon, Wed, Fri at 7:30'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Choose routine…'));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Choose routine'), findsOneWidget);
    expect(find.text('Next'), findsNWidgets(2), reason: 'card label + badge');
    expect(find.text('Pull A'), findsOneWidget);
    expect(find.text('Empty workout'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
