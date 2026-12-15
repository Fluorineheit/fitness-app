import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../readiness/domain/readiness.dart';
import '../../workout/data/workout_repository.dart';
import '../../workout/domain/set_rules.dart';
import '../../workout/providers.dart';
import '../../workout/ui/set_widgets.dart';
import '../domain/chart_data.dart';
import '../domain/training_log.dart';
import 'chart_kit.dart';
import 'progress_section.dart';

/// "+1.2%", "−0.8%", "0%".
String _percent(double v) {
  final r = (v * 10).round() / 10;
  if (r == 0) return '0%';
  final text = r.abs().toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), '');
  return '${r > 0 ? '+' : '−'}$text%';
}

/// Sleep and energy from the check-ins against how strong the workout was.
class ReadinessCard extends ConsumerWidget {
  const ReadinessCard({super.key, required this.log});

  final List<LogEntry> log;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history =
        ref.watch(historyProvider).value ?? const <WorkoutSummary>[];
    final points = ReadinessEffect.points(log, {
      for (final w in history) w.workout.id: w.workout.readiness,
    });
    final slept = points.where((p) => p.readiness.sleepHours != null).toList();
    final rated = points.where((p) => p.readiness.energy != null).toList();
    const enough = ReadinessEffect.enough;
    if (slept.length < enough && rated.length < enough) {
      return ProgressSection(
        title: 'Sleep and energy',
        children: [
          ProgressHint(
            'Compares them with your strength after $enough workouts that '
            'have a check-in and a weighted exercise you did before. '
            '${points.length} so far.',
          ),
        ],
      );
    }

    return ProgressSection(
      title: 'Sleep and energy',
      children: [
        const ProgressHint(
          'Each dot is a workout: its e1RMs against your average over the '
          '${ReadinessEffect.window} workouts before.',
        ),
        if (slept.length >= enough) ...[
          const SizedBox(height: 16),
          const Text('Hours of sleep'),
          const SizedBox(height: 16),
          _Scatter(
            points: slept,
            x: (p) => p.readiness.sleepHours!,
            scale: NiceScale.around(slept.map((p) => p.readiness.sleepHours!)),
            description: 'Strength against hours of sleep',
          ),
          const SizedBox(height: 8),
          _Averages(slept, [
            ('Under 7 h', (p) => p.readiness.sleepHours! < 7),
            ('7 h or more', (p) => p.readiness.sleepHours! >= 7),
          ]),
        ],
        if (rated.length >= enough) ...[
          const SizedBox(height: 20),
          const Text('Energy, 1–5'),
          const SizedBox(height: 16),
          _Scatter(
            points: rated,
            x: (p) => p.readiness.energy!.toDouble(),
            scale: const NiceScale(0.5, Readiness.scale + 0.5, 1),
            description: 'Strength against energy',
          ),
          const SizedBox(height: 8),
          _Averages(rated, [
            ('Energy 1–2', (p) => p.readiness.energy! <= 2),
            ('Energy 3', (p) => p.readiness.energy! == 3),
            ('Energy 4–5', (p) => p.readiness.energy! >= 4),
          ]),
        ],
        const SizedBox(height: 12),
        const ProgressHint('A pattern here is a hint, not proof.'),
      ],
    );
  }
}

/// The averages behind the dots, as text.
class _Averages extends StatelessWidget {
  const _Averages(this.points, this.groups);

  final List<ReadinessPoint> points;
  final List<(String, bool Function(ReadinessPoint))> groups;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (final (label, test) in groups)
        if (ReadinessEffect.average(points, test) case final a?)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              children: [
                Expanded(child: Text(label)),
                Text(
                  '${a.count} ${a.count == 1 ? 'workout' : 'workouts'}',
                  style: ChartKit.tooltipDetail,
                ),
                SizedBox(
                  width: 64,
                  child: Text(
                    _percent(a.change),
                    textAlign: TextAlign.end,
                    style: AppTheme.numbers.copyWith(fontSize: 16),
                  ),
                ),
              ],
            ),
          ),
    ],
  );
}

class _Scatter extends StatelessWidget {
  const _Scatter({
    required this.points,
    required this.x,
    required this.scale,
    required this.description,
  });

  final List<ReadinessPoint> points;
  final double Function(ReadinessPoint) x;
  final NiceScale scale;
  final String description;

  @override
  Widget build(BuildContext context) {
    // 0 % is what everything is compared with, so it is always in view.
    final y = NiceScale.around([0, for (final p in points) p.change]);
    final wholeEnds = scale.min == scale.min.roundToDouble();
    return Semantics(
      label: description,
      child: ExcludeSemantics(
        child: SizedBox(
          height: ChartKit.height,
          child: ScatterChart(
            duration: Duration.zero,
            ScatterChartData(
              minX: scale.min,
              maxX: scale.max,
              minY: y.min,
              maxY: y.max,
              gridData: ChartKit.grid(y, zeroLine: true),
              borderData: FlBorderData(show: false),
              titlesData: ChartKit.titles(
                y,
                _percent,
                bottom: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 24,
                    interval: scale.step,
                    minIncluded: wholeEnds,
                    maxIncluded: wholeEnds,
                    getTitlesWidget: (v, meta) => SideTitleWidget(
                      meta: meta,
                      child: Text(SetFormat.weight(v), style: ChartKit.label),
                    ),
                  ),
                ),
              ),
              scatterTouchData: ScatterTouchData(
                touchSpotThreshold: 12,
                touchTooltipData: ScatterTouchTooltipData(
                  maxContentWidth: 220,
                  fitInsideHorizontally: true,
                  fitInsideVertically: true,
                  getTooltipColor: (_) => ChartKit.tooltipColor,
                  getTooltipItems: (spot) {
                    final p = points.firstWhere(
                      (p) => x(p) == spot.x && p.change == spot.y,
                    );
                    return ScatterTooltipItem(
                      _percent(p.change),
                      textStyle: ChartKit.tooltip,
                      children: [
                        TextSpan(
                          text: '\n${formatDay(p.at)}\n${p.readiness.summary}',
                          style: ChartKit.tooltipDetail,
                        ),
                      ],
                    );
                  },
                ),
              ),
              scatterSpots: [
                for (final p in points)
                  ScatterSpot(
                    x(p),
                    p.change,
                    dotPainter: ChartKit.dot(radius: 6),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
