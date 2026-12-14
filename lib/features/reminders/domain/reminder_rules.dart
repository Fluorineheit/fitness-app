/// Training-day reminders (DESIGN.md › Scheduling): a notification at one
/// time on the chosen weekdays, naming the routine that is next.
class ReminderSettings {
  const ReminderSettings({
    this.days = const {},
    this.hour = 18,
    this.minute = 0,
  });

  /// Weekdays as [DateTime.monday] … [DateTime.sunday]; empty = off.
  final Set<int> days;
  final int hour;
  final int minute;

  bool get isOn => days.isNotEmpty;

  ReminderSettings copyWith({Set<int>? days, int? hour, int? minute}) =>
      ReminderSettings(
        days: days ?? this.days,
        hour: hour ?? this.hour,
        minute: minute ?? this.minute,
      );

  ReminderSettings toggleDay(int weekday) => copyWith(
    days: days.contains(weekday)
        ? ({...days}..remove(weekday))
        : {...days, weekday},
  );

  static const dayNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  /// "18:00", "7:05".
  String get time => '$hour:${minute.toString().padLeft(2, '0')}';

  /// "Mon, Wed, Fri at 18:00", "Every day at 7:30", "Off".
  String describe() {
    if (!isOn) return 'Off';
    final names = days.length == 7
        ? 'Every day'
        : [
            for (var d = DateTime.monday; d <= DateTime.sunday; d++)
              if (days.contains(d)) dayNames[d - 1],
          ].join(', ');
    return '$names at $time';
  }

  Map<String, Object> toJson() => {
    'days': (days.toList()..sort()),
    'hour': hour,
    'minute': minute,
  };

  /// Unknown or broken values fall back to the defaults.
  static ReminderSettings fromJson(Map<String, Object?> json) {
    int? whole(Object? v, int max) => v is int && v >= 0 && v <= max ? v : null;
    final days = json['days'];
    return ReminderSettings(
      days: {
        if (days is List)
          for (final d in days)
            if (d is int && d >= DateTime.monday && d <= DateTime.sunday) d,
      },
      hour: whole(json['hour'], 23) ?? 18,
      minute: whole(json['minute'], 59) ?? 0,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ReminderSettings &&
      other.hour == hour &&
      other.minute == minute &&
      other.days.length == days.length &&
      other.days.containsAll(days);

  @override
  int get hashCode => Object.hash(hour, minute, Object.hashAllUnordered(days));
}

abstract final class ReminderPlan {
  /// Reminders are scheduled this many days ahead and refreshed whenever
  /// the app runs, so they always name the routine that is next.
  static const horizonDays = 28;

  /// The local times to remind at: each chosen weekday at the chosen time,
  /// after [now] and within [horizonDays]. Today's is left out when
  /// [trainedToday] (finished a workout today, or one is in progress).
  static List<DateTime> occurrences(
    ReminderSettings settings,
    DateTime now, {
    bool trainedToday = false,
  }) => [
    for (var d = 0; d < horizonDays; d++)
      if (DateTime(
            now.year,
            now.month,
            now.day + d,
            settings.hour,
            settings.minute,
          )
          case final at
          when settings.days.contains(at.weekday) &&
              at.isAfter(now) &&
              !(d == 0 && trainedToday))
        at,
  ];

  static ({String title, String body}) message(String? nextRoutine) => (
    title: 'Training day',
    body: nextRoutine == null ? 'Time to train' : 'Next up: $nextRoutine',
  );
}
