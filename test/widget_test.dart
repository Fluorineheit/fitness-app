import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:gym_tracker/app.dart';

void main() {
  testWidgets('app shell shows the four tabs and switches between them', (
    tester,
  ) async {
    await tester.pumpWidget(const ProviderScope(child: RepforgeApp()));

    for (final label in ['Home', 'History', 'Exercises', 'Progress']) {
      expect(find.text(label), findsWidgets);
    }
    expect(find.text('Coming in M1–M2'), findsOneWidget);

    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();

    expect(find.text('Coming in M4'), findsOneWidget);
  });
}
