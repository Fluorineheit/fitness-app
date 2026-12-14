/// The rotation: routines are done in order, then it starts over
/// (DESIGN.md › Scheduling). A stored pointer names the routine to do next;
/// it moves on when a routine workout is finished or the user skips.
abstract final class Rotation {
  /// The routine to do next: [pointer] while it is still in [order],
  /// otherwise the first (no pointer yet, or that routine was deleted).
  static String? next(List<String> order, String? pointer) {
    if (order.isEmpty) return null;
    return order.contains(pointer) ? pointer : order.first;
  }

  /// The routine after [id], wrapping around; the first if [id] is gone.
  static String? after(List<String> order, String id) {
    if (order.isEmpty) return null;
    final i = order.indexOf(id);
    return i < 0 ? order.first : order[(i + 1) % order.length];
  }
}
