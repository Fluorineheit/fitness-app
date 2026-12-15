import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../workout/ui/set_widgets.dart';
import '../domain/chart_data.dart';
import '../domain/consistency.dart';
import '../domain/training_log.dart';
import 'chart_kit.dart';
import 'progress_section.dart';

/// Training days of the last weeks: a column per week, brighter with more
/// sets. Tap a day to read it.
class ConsistencyCard extends StatelessWidget {
  const ConsistencyCard({super.key, required this.log, required this.now});

  static const weeks = 16;
  static const _dayNames = ['Mon', '', 'Wed', '', 'Fri', '', 'Sun'];
  static const _namesWidth = 30.0;
  static const _legend = ['Rest', '1–9 sets', '10–19', '20+'];

  final List<LogEntry> log;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final sets = TrainingDays.sets(log);
    final thisWeek = Weeks.of(now);
    final today = DateTime(now.year, now.month, now.day);
    final mondays = [
      for (var i = weeks - 1; i >= 0; i--) Weeks.shift(thisWeek, -i),
    ];
    final trained = sets.keys.where((d) => !d.isBefore(mondays.first)).length;
    final summary =
        '$trained training ${trained == 1 ? 'day' : 'days'} in the last '
        '$weeks weeks';

    return ProgressSection(
      title: 'Consistency',
      children: [
        Text(summary),
        const SizedBox(height: 12),
        Semantics(
          label: summary,
          child: ExcludeSemantics(
            child: LayoutBuilder(
              builder: (context, box) {
                final cell = (box.maxWidth - _namesWidth) / weeks;
                return Column(
                  children: [
                    _months(mondays, cell),
                    for (final (day, name) in _dayNames.indexed)
                      Row(
                        children: [
                          SizedBox(
                            width: _namesWidth,
                            child: Text(name, style: ChartKit.label),
                          ),
                          for (final m in mondays)
                            _Day(
                              day: DateTime(m.year, m.month, m.day + day),
                              today: today,
                              sets: sets,
                              size: cell,
                            ),
                        ],
                      ),
                  ],
                );
              },
            ),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 12,
          runSpacing: 4,
          children: [
            for (final (level, text) in _legend.indexed)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 12,
                    height: 12,
                    decoration: _Day.fill(level),
                  ),
                  const SizedBox(width: 5),
                  Text(text, style: ChartKit.label),
                ],
              ),
          ],
        ),
      ],
    );
  }

  /// Month names above the week they start in.
  static Widget _months(List<DateTime> mondays, double cell) => SizedBox(
    height: 18,
    width: double.infinity,
    child: Stack(
      children: [
        for (final (i, m) in mondays.indexed)
          if (i > 0 && m.month != mondays[i - 1].month)
            PositionedDirectional(
              start: _namesWidth + i * cell,
              child: Text(shortDate(m).split(' ').last, style: ChartKit.label),
            ),
      ],
    ),
  );
}

class _Day extends StatelessWidget {
  const _Day({
    required this.day,
    required this.today,
    required this.sets,
    required this.size,
  });

  final DateTime day;
  final DateTime today;
  final Map<DateTime, int> sets;
  final double size;

  static BoxDecoration fill(int level) => BoxDecoration(
    color: level == 0 ? AppColors.surfaceHigh : AppColors.heat[level - 1],
    borderRadius: BorderRadius.circular(3),
  );

  @override
  Widget build(BuildContext context) {
    if (day.isAfter(today)) return SizedBox.square(dimension: size);
    final n = sets[day] ?? 0;
    final done = n == 0 ? 'rest' : '$n ${n == 1 ? 'set' : 'sets'}';
    return Tooltip(
      triggerMode: TooltipTriggerMode.tap,
      message: '${formatDay(day)}: $done',
      child: SizedBox.square(
        dimension: size,
        child: Padding(
          padding: const EdgeInsets.all(1.5),
          child: DecoratedBox(decoration: fill(TrainingDays.level(n))),
        ),
      ),
    );
  }
}
