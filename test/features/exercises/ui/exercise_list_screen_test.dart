import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_tracker/app.dart';
import 'package:gym_tracker/core/db/app_database.dart';
import 'package:gym_tracker/features/exercises/domain/exercise_classification.dart';
import 'package:gym_tracker/features/exercises/providers.dart';
import 'package:gym_tracker/features/exercises/ui/exercise_list_screen.dart';
import 'package:gym_tracker/features/reminders/domain/reminder_rules.dart';
import 'package:gym_tracker/features/reminders/providers.dart';
import 'package:gym_tracker/features/routines/providers.dart';
import 'package:gym_tracker/features/workout/providers.dart';
import 'package:material_ui/material_ui.dart';

/// The list is served from memory: a real database runs I/O outside the
/// widget-test fake clock, which leaves the loading spinner running forever.
void main() {
  final now = DateTime.utc(2026);
  final library = [
    for (final (id, name) in [('crunch', 'Ab crunch'), ('row', 'Barbell row')])
      Exercise(
        id: id,
        source: ExerciseSource.dataset,
        name: name,
        trackingType: TrackingType.weightReps,
        loadClass: LoadClass.heavy,
        muscleGroup: MuscleGroup.other,
        primaryMuscles: const [],
        secondaryMuscles: const [],
        instructions: const [],
        images: const [],
        updatedAt: now,
        synced: true,
      ),
  ];

  testWidgets('search text survives switching tabs', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          activeWorkoutProvider.overrideWith((ref) => Stream.value(null)),
          routinesProvider.overrideWith((ref) => Stream.value(const [])),
          rotationProvider.overrideWith((ref) => Stream.value(null)),
          reminderSyncProvider.overrideWith((ref) async {}),
          reminderSettingsProvider.overrideWith(
            (ref) => Stream.value(const ReminderSettings()),
          ),
          exerciseListProvider.overrideWith((ref) {
            final query = ref.watch(exerciseFilterProvider).query.toLowerCase();
            return Stream.value([
              for (final e in library)
                if (e.name.toLowerCase().contains(query)) e,
            ]);
          }),
        ],
        child: const RepforgeApp(),
      ),
    );

    await tester.tap(find.text('Exercises').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'ab');
    await tester.pumpAndSettle();
    expect(find.text('Ab crunch'), findsOneWidget);
    expect(find.text('Barbell row'), findsNothing);

    await tester.tap(find.text('Home'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Exercises').last);
    await tester.pumpAndSettle();

    expect(find.widgetWithText(TextField, 'ab'), findsOneWidget);
    expect(find.text('Ab crunch'), findsOneWidget);
    expect(find.text('Barbell row'), findsNothing);

    await tester.tap(find.byTooltip('Clear search'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'ab'), findsNothing);
    expect(find.text('Barbell row'), findsOneWidget);
  });

  testWidgets('pick mode greys out exercises already in the workout', (
    tester,
  ) async {
    final picked = <String>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          exerciseListProvider.overrideWith((ref) => Stream.value(library)),
        ],
        child: MaterialApp(
          home: ExerciseListScreen(
            onPick: (e) => picked.add(e.id),
            exclude: const {'row'},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Already in this workout'), findsOneWidget);
    await tester.tap(find.text('Barbell row'));
    await tester.tap(find.text('Ab crunch'));
    expect(picked, ['crunch']);
  });

  for (final (name, behavior, moves) in [
    ('with the app scroll behavior', const AppScrollBehavior(), true),
    ("with Flutter's default (the bug)", null, false),
  ]) {
    testWidgets('a mouse drag moves the muscle-group chips $name', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(412, 760);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            exerciseListProvider.overrideWith((ref) => Stream.value(library)),
          ],
          child: MaterialApp(
            scrollBehavior: behavior,
            home: const ExerciseListScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final chips = find
          .ancestor(
            of: find.text('Calisthenics'),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.drag(
        find.text('Calisthenics'),
        const Offset(-200, 0),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      expect(tester.state<ScrollableState>(chips).position.pixels > 0, moves);
    });
  }
}
