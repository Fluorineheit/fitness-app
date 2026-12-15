import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_tracker/core/db/app_database.dart';
import 'package:gym_tracker/core/platform/platform_providers.dart';
import 'package:gym_tracker/core/theme/app_theme.dart';
import 'package:gym_tracker/features/readiness/data/bodyweight_repository.dart';
import 'package:gym_tracker/features/readiness/domain/readiness.dart';
import 'package:gym_tracker/features/readiness/providers.dart';
import 'package:gym_tracker/features/readiness/ui/bodyweight_screen.dart';
import 'package:gym_tracker/features/readiness/ui/check_in.dart';
import 'package:gym_tracker/features/workout/data/workout_repository.dart';
import 'package:gym_tracker/features/workout/providers.dart';
import 'package:material_ui/material_ui.dart';

/// No database I/O under the widget-test clock: answers come from memory.
class _Workouts extends WorkoutRepository {
  _Workouts(super.db);

  final saved = <Readiness>[];

  @override
  Future<Readiness?> lastReadiness({String? except}) async =>
      const Readiness(sleepHours: 6);

  @override
  Future<void> setReadiness(String workoutId, Readiness r) async =>
      saved.add(r);
}

class _Bodyweights extends BodyweightRepository {
  _Bodyweights(super.db);

  final logged = <(double, String?)>[];
  final deleted = <String>[];

  @override
  Future<void> log(double kg, {String? day}) async => logged.add((kg, day));

  @override
  Future<void> delete(String id) async => deleted.add(id);
}

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  final now = DateTime(2026, 12, 15, 8);

  Future<void> show(
    WidgetTester tester,
    Widget home, {
    WorkoutRepository? workouts,
    BodyweightRepository? bodyweights,
    List<Bodyweight> readings = const [],
  }) async {
    tester.view.physicalSize = const Size(412, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          clockProvider.overrideWithValue(() => now),
          if (workouts != null)
            workoutRepositoryProvider.overrideWithValue(workouts),
          if (bodyweights != null)
            bodyweightRepositoryProvider.overrideWithValue(bodyweights),
          bodyweightsProvider.overrideWith((ref) => Stream.value(readings)),
        ],
        child: MaterialApp(theme: AppTheme.dark(), home: home),
      ),
    );
    await tester.pumpAndSettle();
  }

  Workout workout({Readiness r = const Readiness()}) => Workout(
    id: 'w',
    startedAt: now,
    sleepHours: r.sleepHours,
    sleepQuality: r.sleepQuality,
    energy: r.energy,
    updatedAt: now,
    synced: false,
  );

  Widget card(Workout w, {int doneSets = 0}) => Scaffold(
    body: CheckInCard(workout: w, doneSets: doneSets),
  );

  testWidgets('check in: starts from the last sleep, saves the answers', (
    tester,
  ) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = _Workouts(db);
    await show(tester, card(workout()), workouts: repo);
    expect(find.text('How are you today?'), findsOneWidget);

    await tester.tap(find.text('Check in'));
    await tester.pumpAndSettle();
    expect(find.text('6'), findsOneWidget, reason: 'sleep from last time');
    await tester.tap(find.byTooltip('More hours of sleep'));
    await tester.tap(find.text('4').first); // sleep quality
    await tester.tap(find.text('3').last); // energy
    await tester.pump();
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(repo.saved, [
      const Readiness(sleepHours: 6.5, sleepQuality: 4, energy: 3),
    ]);
  });

  testWidgets('Skip hides the card; it is gone once a set is done', (
    tester,
  ) async {
    await show(tester, card(workout()));
    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();
    expect(find.text('How are you today?'), findsNothing);

    await show(tester, card(workout(), doneSets: 1));
    expect(find.text('How are you today?'), findsNothing);
  });

  testWidgets('a filled check-in is one line', (tester) async {
    await show(
      tester,
      card(workout(r: const Readiness(sleepHours: 7, energy: 4)), doneSets: 3),
    );
    expect(find.text('Slept 7 h · energy 4/5'), findsOneWidget);
  });

  testWidgets('bodyweight log: shows changes, logs, edits and deletes', (
    tester,
  ) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = _Bodyweights(db);
    Bodyweight b(String id, String day, double kg) =>
        Bodyweight(id: id, day: day, kg: kg, updatedAt: now, synced: false);
    await show(
      tester,
      const BodyweightScreen(),
      bodyweights: repo,
      readings: [b('b', '2026-12-14', 72.4), b('a', '2026-12-01', 73)],
    );
    expect(find.text('Yesterday'), findsOneWidget);
    expect(find.text('−0.6 kg since Tue 1 Dec'), findsOneWidget);

    await tester.tap(find.text("Log today's weight"));
    await tester.pumpAndSettle();
    expect(find.text('72.4'), findsOneWidget, reason: 'starts from the latest');
    await tester.tap(find.byTooltip('Less kg'));
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(repo.logged, [(72.3, null)]);

    await tester.tap(find.text('Yesterday'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete reading'));
    await tester.pumpAndSettle();
    expect(repo.deleted, ['b']);
  });
}
