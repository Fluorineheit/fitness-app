import 'dart:async';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_tracker/core/db/app_database.dart';
import 'package:gym_tracker/features/exercises/data/exercise_repository.dart';
import 'package:gym_tracker/features/exercises/domain/exercise_classification.dart';
import 'package:gym_tracker/features/exercises/providers.dart';
import 'package:gym_tracker/features/exercises/ui/exercise_detail_screen.dart';
import 'package:material_ui/material_ui.dart';

/// Serves the exercise from memory (a real database query never settles in
/// a widget test) and records what the screen saves.
class _FakeRepo extends ExerciseRepository {
  _FakeRepo(this.exercise) : super(AppDatabase(NativeDatabase.memory()));

  final Exercise exercise;
  final saved = <double?>[];
  final details = StreamController<ExerciseDetail?>.broadcast();
  double? incrementKg;

  ExerciseDetail get detail => ExerciseDetail(
    exercise: exercise,
    chain: const [],
    notes: ExerciseNote(
      exerciseId: exercise.id,
      myCues: '',
      commonMistakes: '',
      incrementKg: incrementKg,
      updatedAt: DateTime.utc(2026),
      synced: false,
    ),
  );

  @override
  Future<void> setIncrement(String exerciseId, double? kg) async {
    saved.add(kg);
    incrementKg = kg;
    details.add(detail);
  }
}

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  Exercise exercise(TrackingType type) => Exercise(
    id: 'bench',
    source: ExerciseSource.dataset,
    name: 'Bench press',
    trackingType: type,
    loadClass: LoadClass.heavy,
    muscleGroup: MuscleGroup.chest,
    primaryMuscles: const [],
    secondaryMuscles: const [],
    instructions: const [],
    images: const [],
    equipment: 'barbell',
    updatedAt: DateTime.utc(2026),
    synced: true,
  );

  Future<_FakeRepo> open(WidgetTester tester, TrackingType type) async {
    tester.view
      ..physicalSize = const Size(412, 760)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repo = _FakeRepo(exercise(type));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          exerciseRepositoryProvider.overrideWithValue(repo),
          exerciseDetailProvider('bench').overrideWith((ref) async* {
            yield repo.detail;
            yield* repo.details.stream;
          }),
        ],
        child: const MaterialApp(
          home: ExerciseDetailScreen(exerciseId: 'bench'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return repo;
  }

  Finder stepCard() =>
      find.ancestor(of: find.text('Weight step'), matching: find.byType(Card));

  Future<void> tapInCard(WidgetTester tester, Finder target) async {
    final inCard = find.descendant(of: stepCard(), matching: target);
    await tester.ensureVisible(inCard);
    await tester.pumpAndSettle();
    await tester.tap(inCard);
    await tester.pumpAndSettle();
  }

  testWidgets('the weight step steps through the choices and resets', (
    tester,
  ) async {
    final repo = await open(tester, TrackingType.weightReps);
    expect(
      find.descendant(of: stepCard(), matching: find.text('2.5')),
      findsOneWidget,
      reason: 'barbell default',
    );
    expect(find.textContaining('Reset to default'), findsNothing);

    await tapInCard(tester, find.byTooltip('Less kg'));
    expect(repo.saved.last, 2);
    expect(
      find.descendant(of: stepCard(), matching: find.text('2')),
      findsOneWidget,
    );

    await tapInCard(tester, find.text('Reset to default (2.5 kg)'));
    expect(repo.saved.last, isNull);

    await tapInCard(tester, find.byTooltip('More kg'));
    expect(repo.saved.last, 4);
  });

  testWidgets('tapping the value picks a step; the default saves as none', (
    tester,
  ) async {
    final repo = await open(tester, TrackingType.weightReps);
    await tapInCard(tester, find.text('2.5'));
    await tester.tap(find.text('1.25 kg'));
    await tester.pumpAndSettle();
    expect(repo.saved.last, 1.25);

    await tapInCard(tester, find.text('1.25'));
    await tester.tap(find.text('2.5 kg'));
    await tester.pumpAndSettle();
    expect(repo.saved.last, isNull, reason: 'same as the barbell default');
  });

  testWidgets('holds have no weight step', (tester) async {
    await open(tester, TrackingType.hold);
    expect(find.text('Weight step'), findsNothing);
  });
}
