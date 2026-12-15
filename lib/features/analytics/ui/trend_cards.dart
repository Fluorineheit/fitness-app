import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../readiness/domain/readiness.dart';
import '../../readiness/providers.dart';
import '../../workout/data/workout_repository.dart';
import '../../workout/domain/set_rules.dart';
import '../../workout/providers.dart';
import '../../workout/ui/set_widgets.dart';
import '../domain/chart_data.dart';
import '../domain/records.dart';
import '../domain/training_log.dart';
import '../providers.dart';
import 'chart_kit.dart';
import 'progress_section.dart';

String _kg(double v) => '${SetFormat.weight((v * 10).roundToDouble() / 10)} kg';

/// Estimated max over time for one exercise; tap its name for another.
class StrengthCard extends ConsumerWidget {
  const StrengthCard({super.key, required this.log});

  final List<LogEntry> log;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final names = {for (final e in log) e.exerciseId: e.exerciseName};
    final trends = {
      for (final id in names.keys)
        if (Records.trend(log, id) case final t when t.isNotEmpty) id: t,
    };
    if (trends.isEmpty) {
      return const ProgressSection(
        title: 'Strength',
        children: [
          ProgressHint(
            'Log a weighted exercise with 12 reps or fewer to follow its '
            'estimated one-rep max (e1RM).',
          ),
        ],
      );
    }

    final picked = ref.watch(trendExerciseProvider);
    final id = trends.containsKey(picked)
        ? picked!
        : trends.keys.reduce(
            (a, b) => trends[b]!.length > trends[a]!.length ? b : a,
          );
    final trend = trends[id]!;
    final first = trend.first;
    final last = trend.last;

    return ProgressSection(
      title: 'Strength',
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(AppTheme.radius),
          onTap: trends.length < 2
              ? null
              : () => _choose(context, ref, trends.keys, names, id),
          child: SizedBox(
            height: 48,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    names[id]!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (trends.length > 1) const Icon(Icons.expand_more),
              ],
            ),
          ),
        ),
        ProgressFigure(_kg(last.e1rm)),
        ProgressHint(
          trend.length == 1
              ? 'estimated max (e1RM) · another training day draws the line'
              : 'estimated max (e1RM) · '
                    '${BodyweightRules.change(last.e1rm - first.e1rm)} since '
                    '${shortDate(first.at, other: last.at)}',
        ),
        if (trend.length > 1) ...[
          const SizedBox(height: 16),
          TrendChart(
            points: [for (final p in trend) (at: p.at, value: p.e1rm)],
            format: _kg,
            description:
                '${names[id]} estimated max from ${_kg(first.e1rm)} to '
                '${_kg(last.e1rm)} over ${trend.length} days',
          ),
        ],
      ],
    );
  }

  Future<void> _choose(
    BuildContext context,
    WidgetRef ref,
    Iterable<String> ids,
    Map<String, String> names,
    String current,
  ) async {
    final sorted = ids.toList()..sort((a, b) => names[a]!.compareTo(names[b]!));
    final id = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheet) => ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(sheet).height * 0.7,
        ),
        child: ListView(
          shrinkWrap: true,
          padding: EdgeInsets.only(
            bottom: 16 + MediaQuery.paddingOf(sheet).bottom,
          ),
          children: [
            for (final id in sorted)
              ListTile(
                minTileHeight: AppTheme.tapTarget,
                title: Text(names[id]!),
                trailing: id == current
                    ? const Icon(Icons.check, color: AppColors.accent)
                    : null,
                onTap: () => Navigator.of(sheet).pop(id),
              ),
          ],
        ),
      ),
    );
    if (id != null) ref.read(trendExerciseProvider.notifier).pick(id);
  }
}

/// Minutes of the latest workouts as columns.
class WorkoutLengthCard extends ConsumerWidget {
  const WorkoutLengthCard({super.key});

  static const _shown = 12;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history =
        ref.watch(historyProvider).value ?? const <WorkoutSummary>[];
    final latest = history
        .where((w) => WorkoutLengths.isPlausible(w.duration))
        .take(_shown)
        .toList()
        .reversed
        .toList();
    final open = history
        .where((w) => w.duration > WorkoutLengths.leftOpen)
        .length;
    final note = open == 0
        ? null
        : 'Not counted: $open ${open == 1 ? 'workout' : 'workouts'} left open '
              'for over ${WorkoutLengths.leftOpen.inHours} hours.';
    if (latest.length < 2) {
      return ProgressSection(
        title: 'Workout length',
        children: [
          const ProgressHint('Shows after two finished workouts.'),
          if (note != null) ProgressHint(note),
        ],
      );
    }

    final minutes = [for (final w in latest) w.duration.inSeconds / 60];
    final mean = formatLength(
      Duration(
        seconds: (minutes.reduce((a, b) => a + b) / minutes.length * 60)
            .round(),
      ),
    );
    final y = NiceScale.around(minutes, fromZero: true, minStep: 5);
    DateTime at(int i) => latest[i].workout.startedAt.toLocal();

    return ProgressSection(
      title: 'Workout length',
      children: [
        ProgressFigure(mean),
        ProgressHint('average of the last ${latest.length} workouts'),
        const SizedBox(height: 16),
        Semantics(
          label:
              'Length of the last ${latest.length} workouts, $mean on average',
          child: ExcludeSemantics(
            child: SizedBox(
              height: ChartKit.height,
              child: BarChart(
                duration: Duration.zero,
                BarChartData(
                  minY: y.min,
                  maxY: y.max,
                  gridData: ChartKit.grid(y),
                  borderData: FlBorderData(show: false),
                  titlesData: ChartKit.titles(y, (v) => '${v.round()} m'),
                  barTouchData: BarTouchData(
                    touchExtraThreshold: const EdgeInsets.symmetric(
                      horizontal: 6,
                    ),
                    allowTouchBarBackDraw: true,
                    touchTooltipData: BarTouchTooltipData(
                      fitInsideHorizontally: true,
                      fitInsideVertically: true,
                      getTooltipColor: (_) => ChartKit.tooltipColor,
                      getTooltipItem: (_, i, _, _) => BarTooltipItem(
                        formatLength(latest[i].duration),
                        ChartKit.tooltip,
                        children: [
                          TextSpan(
                            text: '\n${formatDay(at(i))}',
                            style: ChartKit.tooltipDetail,
                          ),
                        ],
                      ),
                    ),
                  ),
                  barGroups: [
                    for (final (i, m) in minutes.indexed)
                      BarChartGroupData(
                        x: i,
                        barRods: [
                          BarChartRodData(
                            toY: m,
                            width: 14,
                            color: AppColors.chart,
                            borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(4),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
        DateEnds(first: at(0), last: at(latest.length - 1)),
        if (note != null) ...[const SizedBox(height: 8), ProgressHint(note)],
      ],
    );
  }
}

/// Bodyweight over time, from the log on Home.
class BodyweightTrendCard extends ConsumerWidget {
  const BodyweightTrendCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final points = <TrendPoint>[
      for (final b in (ref.watch(bodyweightsProvider).value ?? []).reversed)
        (at: BodyweightRules.parseDay(b.day), value: b.kg),
    ];
    if (points.length < 2) {
      return const ProgressSection(
        title: 'Bodyweight',
        children: [
          ProgressHint(
            'Log your weight on two days (Home › Bodyweight) for a trend.',
          ),
        ],
      );
    }
    final first = points.first;
    final last = points.last;
    return ProgressSection(
      title: 'Bodyweight',
      children: [
        ProgressFigure(_kg(last.value)),
        ProgressHint(
          '${BodyweightRules.change(last.value - first.value)} since '
          '${shortDate(first.at, other: last.at)}',
        ),
        const SizedBox(height: 16),
        TrendChart(
          points: points,
          format: _kg,
          description:
              'Bodyweight from ${_kg(first.value)} to ${_kg(last.value)} over '
              '${points.length} readings',
        ),
      ],
    );
  }
}
