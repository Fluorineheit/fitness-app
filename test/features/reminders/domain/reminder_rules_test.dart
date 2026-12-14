import 'package:flutter_test/flutter_test.dart';
import 'package:gym_tracker/features/reminders/domain/reminder_rules.dart';

void main() {
  const mwf = ReminderSettings(
    days: {DateTime.monday, DateTime.wednesday, DateTime.friday},
  );
  // Monday 14 Dec 2026, local time.
  final monday = DateTime(2026, 12, 14);

  group('occurrences', () {
    for (final (name, settings, now, trainedToday, first, count) in [
      ('off → none', const ReminderSettings(), monday, false, null, 0),
      (
        'before the time → today first',
        mwf,
        monday.add(const Duration(hours: 9)),
        false,
        DateTime(2026, 12, 14, 18),
        12,
      ),
      (
        'after the time → Wednesday first',
        mwf,
        monday.add(const Duration(hours: 19)),
        false,
        DateTime(2026, 12, 16, 18),
        11,
      ),
      (
        'trained today → Wednesday first',
        mwf,
        monday.add(const Duration(hours: 9)),
        true,
        DateTime(2026, 12, 16, 18),
        11,
      ),
      (
        'every day at 7:30',
        ReminderSettings(days: {1, 2, 3, 4, 5, 6, 7}, hour: 7, minute: 30),
        monday,
        false,
        DateTime(2026, 12, 14, 7, 30),
        28,
      ),
    ]) {
      test(name, () {
        final at = ReminderPlan.occurrences(
          settings,
          now,
          trainedToday: trainedToday,
        );
        expect(at.firstOrNull, first);
        expect(at, hasLength(count));
        expect(
          at.every(
            (t) => settings.days.contains(t.weekday) && t.hour == settings.hour,
          ),
          isTrue,
        );
      });
    }

    test('crosses months and years', () {
      final at = ReminderPlan.occurrences(
        const ReminderSettings(days: {DateTime.friday}),
        DateTime(2026, 12, 28),
      );
      expect(at.first, DateTime(2027, 1, 1, 18));
      expect(at.last, DateTime(2027, 1, 22, 18));
    });
  });

  group('describe', () {
    for (final (settings, want) in [
      (const ReminderSettings(), 'Off'),
      (mwf, 'Mon, Wed, Fri at 18:00'),
      (
        const ReminderSettings(days: {7, 1}, hour: 7, minute: 5),
        'Mon, Sun at 7:05',
      ),
      (
        const ReminderSettings(days: {1, 2, 3, 4, 5, 6, 7}),
        'Every day at 18:00',
      ),
    ]) {
      test(want, () => expect(settings.describe(), want));
    }
  });

  test('toggleDay adds and removes', () {
    expect(mwf.toggleDay(DateTime.monday).days, {
      DateTime.wednesday,
      DateTime.friday,
    });
    expect(const ReminderSettings().toggleDay(DateTime.sunday).days, {
      DateTime.sunday,
    });
  });

  test('json round trip, and junk falls back to defaults', () {
    final s = mwf.copyWith(hour: 6, minute: 45);
    expect(ReminderSettings.fromJson(s.toJson()), s);
    expect(
      ReminderSettings.fromJson({
        'days': [0, 3, 9, 'x'],
        'hour': 30,
        'minute': -1,
      }),
      const ReminderSettings(days: {3}),
    );
  });

  test('message names the next routine', () {
    expect(ReminderPlan.message('Pull A').body, 'Next up: Pull A');
    expect(ReminderPlan.message(null).body, 'Time to train');
  });
}
