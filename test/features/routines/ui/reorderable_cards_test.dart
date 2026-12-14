import 'package:flutter_test/flutter_test.dart';
import 'package:gym_tracker/core/theme/app_theme.dart';
import 'package:gym_tracker/features/routines/ui/reorderable_cards.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  /// Items come from [items]; a drop is only recorded, like a database
  /// save that has not come back yet.
  Future<List<List<String>>> pump(
    WidgetTester tester,
    List<String> items,
  ) async {
    tester.view.physicalSize = const Size(412, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final saved = <List<String>>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: Scaffold(
          body: ReorderableCards<String>(
            items: items,
            idOf: (s) => s,
            onReorder: saved.add,
            padding: const EdgeInsets.all(16),
            tileBuilder: (context, s, i) => ListTile(
              minTileHeight: 72,
              leading: const SizedBox.square(dimension: 48),
              title: Text(s),
              subtitle: const Text('3 × 8–12 reps · 2 warm-ups'),
            ),
          ),
        ),
      ),
    );
    return saved;
  }

  /// The visible card (its Material), without the gap below it.
  Rect card(WidgetTester tester, String name) => tester.getRect(
    find
        .descendant(
          of: find.ancestor(of: find.text(name), matching: find.byType(Card)),
          matching: find.byType(Material),
        )
        .first,
  );

  testWidgets('long names stay inside their card', (tester) async {
    const long = 'Advanced Kettlebell Windmill With A Very Long Name';
    await pump(tester, ['Legs A', long, 'Calf Raise']);
    final text = tester.getRect(find.text('3 × 8–12 reps · 2 warm-ups').at(1));
    final box = card(tester, long);
    expect(box.bottom, greaterThanOrEqualTo(text.bottom + 8));
    expect(
      card(tester, 'Calf Raise').top,
      greaterThanOrEqualTo(box.bottom + 8),
      reason: 'a gap between cards',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('the grip fills the right end of the card', (tester) async {
    await pump(tester, ['Legs A', 'Calf Raise']);
    final box = card(tester, 'Legs A');
    final grip = tester.renderObject(
      find.descendant(
        of: find.descendant(
          of: find.ancestor(
            of: find.text('Legs A'),
            matching: find.byType(Card),
          ),
          matching: find.byType(ReorderableDragStartListener),
        ),
        matching: find.byType(ColoredBox),
      ),
    );
    // Near the card's corners, well away from the 24-pixel icon.
    for (final point in [
      box.topRight + const Offset(-60, 4),
      box.bottomRight + const Offset(-4, -4),
    ]) {
      final hits = tester.hitTestOnBinding(point);
      expect(
        hits.path.any((e) => e.target == grip),
        isTrue,
        reason: 'touch at $point starts a drag',
      );
    }
  });

  testWidgets('a drop shows the new order before the save comes back', (
    tester,
  ) async {
    final saved = await pump(tester, ['A', 'B', 'C']);
    final grip = find.descendant(
      of: find.ancestor(of: find.text('C'), matching: find.byType(Card)),
      matching: find.byIcon(Icons.drag_handle),
    );
    final gesture = await tester.startGesture(tester.getCenter(grip));
    await tester.pump(const Duration(milliseconds: 100));
    await gesture.moveBy(const Offset(0, -300), timeStamp: Duration.zero);
    await tester.pump(const Duration(milliseconds: 100));
    await gesture.up();
    await tester.pumpAndSettle();

    expect(saved, [
      ['C', 'A', 'B'],
    ]);
    // Still not saved (items unchanged), yet shown in the new order.
    final tops = [
      for (final s in ['C', 'A', 'B']) card(tester, s).top,
    ];
    expect(tops, orderedEquals([...tops]..sort()));

    // Once the save arrives, nothing moves.
    await pump(tester, ['C', 'A', 'B']);
    expect([
      for (final s in ['C', 'A', 'B']) card(tester, s).top,
    ], tops);
  });
}
