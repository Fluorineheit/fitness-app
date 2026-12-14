import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// A list of cards, each a [ListTile] with a drag grip on its right end.
///
/// A drop shows the new order at once and then saves it through
/// [onReorder]. Waiting for the saved order to come back from the database
/// would show the old order for a frame or two: every card would blink
/// back and forth.
class ReorderableCards<T> extends StatefulWidget {
  const ReorderableCards({
    super.key,
    required this.items,
    required this.idOf,
    required this.onReorder,
    required this.tileBuilder,
    this.padding,
    this.header,
  });

  final List<T> items;
  final String Function(T item) idOf;

  /// Every id, in the new order.
  final void Function(List<String> ids) onReorder;

  /// The card's content; [index] is its place in the shown order.
  final ListTile Function(BuildContext context, T item, int index) tileBuilder;
  final EdgeInsets? padding;
  final Widget? header;

  /// Width of the grip, which takes the whole height of the card.
  static const gripWidth = 64.0;

  @override
  State<ReorderableCards<T>> createState() => _ReorderableCardsState<T>();
}

class _ReorderableCardsState<T> extends State<ReorderableCards<T>> {
  /// The order just dropped, until the saved order arrives.
  List<String>? _dropped;

  List<T> _shown() {
    final items = widget.items;
    final dropped = _dropped;
    if (dropped == null) return items;
    final ids = [for (final i in items) widget.idOf(i)];
    final sameItems =
        ids.length == dropped.length && ids.toSet().containsAll(dropped);
    if (!sameItems || listEquals(ids, dropped)) {
      // Saved (or the list itself changed): show what is stored.
      _dropped = null;
      return items;
    }
    final byId = {for (final i in items) widget.idOf(i): i};
    return [for (final id in dropped) byId[id] as T];
  }

  @override
  Widget build(BuildContext context) {
    final shown = _shown();
    return ReorderableListView.builder(
      padding: widget.padding,
      header: widget.header,
      buildDefaultDragHandles: false,
      itemCount: shown.length,
      onReorderItem: (from, to) {
        final ids = [for (final i in shown) widget.idOf(i)];
        ids.insert(to, ids.removeAt(from));
        setState(() => _dropped = ids);
        widget.onReorder(ids);
      },
      itemBuilder: (context, i) {
        final item = shown[i];
        return Card(
          key: ValueKey(widget.idOf(item)),
          margin: const EdgeInsets.only(bottom: 8),
          child: Stack(
            children: [
              // The tile sets the card's height, however many lines its
              // text takes; the grip fills that height beside it.
              Padding(
                padding: const EdgeInsetsDirectional.only(
                  end: ReorderableCards.gripWidth,
                ),
                child: widget.tileBuilder(context, item, i),
              ),
              PositionedDirectional(
                top: 0,
                bottom: 0,
                end: 0,
                width: ReorderableCards.gripWidth,
                child: _Grip(index: i),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// The whole right end of the card starts a drag, not just the icon.
class _Grip extends StatelessWidget {
  const _Grip({required this.index});

  final int index;

  @override
  Widget build(BuildContext context) => ReorderableDragStartListener(
    index: index,
    child: const ColoredBox(
      // Transparent but opaque to touches: the space around the icon counts.
      color: Colors.transparent,
      child: Center(child: Icon(Icons.drag_handle)),
    ),
  );
}
