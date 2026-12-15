import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:gym_tracker/app.dart';
import 'package:gym_tracker/features/analytics/providers.dart';
import 'package:gym_tracker/features/reminders/domain/reminder_rules.dart';
import 'package:gym_tracker/features/reminders/providers.dart';
import 'package:gym_tracker/features/routines/providers.dart';
import 'package:gym_tracker/features/workout/providers.dart';

void main() {
  testWidgets('app shell shows the four tabs and switches between them', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          activeWorkoutProvider.overrideWith((ref) => Stream.value(null)),
          historyProvider.overrideWith((ref) => Stream.value(const [])),
          trainingLogProvider.overrideWith((ref) => Stream.value(const [])),
          routinesProvider.overrideWith((ref) => Stream.value(const [])),
          rotationProvider.overrideWith((ref) => Stream.value(null)),
          reminderSyncProvider.overrideWith((ref) async {}),
          reminderSettingsProvider.overrideWith(
            (ref) => Stream.value(const ReminderSettings()),
          ),
        ],
        child: const RepforgeApp(),
      ),
    );
    await tester.pumpAndSettle();

    for (final label in ['Home', 'History', 'Exercises', 'Progress']) {
      expect(find.text(label), findsWidgets);
    }
    expect(find.text('Start empty workout'), findsOneWidget);
    expect(
      find.text('Plan your workouts and the order you do them in'),
      findsOneWidget,
    );
    expect(find.text('Off · pick your training days'), findsOneWidget);

    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();
    expect(find.text('Finished workouts show up here'), findsOneWidget);

    await tester.tap(find.text('Progress'));
    await tester.pumpAndSettle();
    expect(find.text('Log a workout to see your progress'), findsOneWidget);
  });
}
