import '../../exercises/domain/exercise_classification.dart';
import 'set_rules.dart';

/// How long to rest after a set (DESIGN.md › Rest timer): the exercise's
/// heavy / light class, or one minute after a warm-up.
abstract final class RestRules {
  static const warmup = Duration(minutes: 1);
  static const step = Duration(seconds: 30);

  static Duration target(LoadClass loadClass, SetKind kind) =>
      kind == SetKind.warmup ? warmup : loadClass.defaultRest;
}

/// A running rest, stored as its end time rather than a tick counter, so it
/// survives the app being closed.
class RestPeriod {
  const RestPeriod({
    required this.setId,
    required this.startedAt,
    required this.endsAt,
  });

  factory RestPeriod.start(String setId, DateTime now, Duration length) =>
      RestPeriod(setId: setId, startedAt: now, endsAt: now.add(length));

  /// The set whose Done started this rest; the rest taken is saved on it.
  final String setId;
  final DateTime startedAt;
  final DateTime endsAt;

  Duration get length => endsAt.difference(startedAt);

  Duration remaining(DateTime now) {
    final left = endsAt.difference(now);
    return left.isNegative ? Duration.zero : left;
  }

  bool isOver(DateTime now) => !now.isBefore(endsAt);

  /// 0.0 just started … 1.0 over.
  double progress(DateTime now) {
    final total = length.inMilliseconds;
    if (total <= 0) return 1;
    return (now.difference(startedAt).inMilliseconds / total).clamp(0.0, 1.0);
  }

  /// −30 / +30. The end never moves before the start; moving it to now or
  /// earlier ends the rest.
  RestPeriod shift(Duration by) {
    final moved = endsAt.add(by);
    return RestPeriod(
      setId: setId,
      startedAt: startedAt,
      endsAt: moved.isBefore(startedAt) ? startedAt : moved,
    );
  }

  /// Seconds actually rested if the rest ends at [endedAt]: the time until
  /// Skip, or the full length if it ran out.
  int restedSeconds(DateTime endedAt) {
    final end = endedAt.isBefore(endsAt) ? endedAt : endsAt;
    final rested = end.difference(startedAt);
    return rested.isNegative ? 0 : (rested.inMilliseconds / 1000).round();
  }

  Map<String, Object> toJson() => {
    'setId': setId,
    'startedAt': startedAt.toUtc().toIso8601String(),
    'endsAt': endsAt.toUtc().toIso8601String(),
  };

  static RestPeriod? fromJson(Map<String, Object?> json) {
    final setId = json['setId'];
    final started = DateTime.tryParse('${json['startedAt']}');
    final ends = DateTime.tryParse('${json['endsAt']}');
    if (setId is! String || started == null || ends == null) return null;
    return RestPeriod(setId: setId, startedAt: started, endsAt: ends);
  }

  @override
  bool operator ==(Object other) =>
      other is RestPeriod &&
      other.setId == setId &&
      other.startedAt == startedAt &&
      other.endsAt == endsAt;

  @override
  int get hashCode => Object.hash(setId, startedAt, endsAt);
}
