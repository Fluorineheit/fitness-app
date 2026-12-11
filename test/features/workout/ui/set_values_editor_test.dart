import 'package:flutter_test/flutter_test.dart';
import 'package:gym_tracker/core/theme/app_theme.dart';
import 'package:gym_tracker/features/exercises/domain/exercise_classification.dart';
import 'package:gym_tracker/features/workout/domain/set_rules.dart';
import 'package:gym_tracker/features/workout/ui/set_widgets.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<List<SetValues>> pump(
    WidgetTester tester,
    TrackingType type,
    SetValues start,
  ) async {
    final changes = <SetValues>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => SetValuesEditor(
              type: type,
              values: changes.lastOrNull ?? start,
              loadStep: 2.5,
              onChanged: (v) => setState(() => changes.add(v)),
            ),
          ),
        ),
      ),
    );
    return changes;
  }

  testWidgets('typing a weight closes the dialog without errors', (
    tester,
  ) async {
    final changes = await pump(
      tester,
      TrackingType.weightReps,
      const SetValues(weightKg: 20, reps: 8),
    );

    await tester.tap(find.text('20'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '0');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(
      changes.last,
      const SetValues(weightKg: 2.5, reps: 8),
      reason: 'raised to one load step',
    );
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('submitting from the keyboard works too', (tester) async {
    final changes = await pump(
      tester,
      TrackingType.weightReps,
      const SetValues(weightKg: 20, reps: 8),
    );

    await tester.tap(find.text('8'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '12');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(changes.last, const SetValues(weightKg: 20, reps: 12));
  });
}
