import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../domain/chart_data.dart';

/// One date and value on a line chart.
typedef TrendPoint = ({DateTime at, double value});

/// "10 Dec", with the year when [other] is in another one.
String shortDate(DateTime d, {DateTime? other}) {
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  final year = other == null || other.year == d.year ? '' : ' ${d.year}';
  return '${d.day} ${months[d.month - 1]}$year';
}

/// Parts every chart shares: quiet grid, muted labels, one tooltip style.
abstract final class ChartKit {
  static const height = 180.0;
  static const axisWidth = 44.0;

  static const _grid = FlLine(color: AppColors.surfaceHigh, strokeWidth: 1);
  static const label = TextStyle(
    fontSize: 11,
    color: AppColors.textMuted,
    fontFeatures: [FontFeature.tabularFigures()],
  );
  static const tooltip = TextStyle(
    fontSize: 14,
    fontWeight: FontWeight.w600,
    color: AppColors.textPrimary,
  );
  static const tooltipDetail = TextStyle(
    fontSize: 12,
    fontWeight: FontWeight.w400,
    color: AppColors.textMuted,
  );
  static const tooltipColor = AppColors.surfaceHigh;

  /// Horizontal lines at each step; [zeroLine] marks the 0 everything is
  /// compared with.
  static FlGridData grid(NiceScale y, {bool zeroLine = false}) => FlGridData(
    drawVerticalLine: false,
    horizontalInterval: y.step,
    getDrawingHorizontalLine: (v) => zeroLine && v.abs() < y.step / 2
        ? const FlLine(
            color: AppColors.textMuted,
            strokeWidth: 1.5,
            dashArray: [6, 4],
          )
        : _grid,
  );

  static FlTitlesData titles(
    NiceScale y,
    String Function(double) left, {
    AxisTitles bottom = const AxisTitles(),
  }) => FlTitlesData(
    topTitles: const AxisTitles(),
    rightTitles: const AxisTitles(),
    bottomTitles: bottom,
    leftTitles: AxisTitles(
      sideTitles: SideTitles(
        showTitles: true,
        reservedSize: axisWidth,
        interval: y.step,
        getTitlesWidget: (v, meta) => SideTitleWidget(
          meta: meta,
          child: Text(left(v), style: label),
        ),
      ),
    ),
  );

  /// A dot with a ring in the card's colour, so it stays apart from lines
  /// and other dots.
  static FlDotCirclePainter dot({double radius = 4}) => FlDotCirclePainter(
    radius: radius,
    color: AppColors.chart,
    strokeWidth: 2,
    strokeColor: AppColors.surface,
  );
}

/// The first and last date under a chart.
class DateEnds extends StatelessWidget {
  const DateEnds({super.key, required this.first, required this.last});

  final DateTime first;
  final DateTime last;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: ChartKit.axisWidth, top: 6),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(shortDate(first, other: last), style: ChartKit.label),
        // Everything on one day needs its date only once.
        if (!DateUtils.isSameDay(first, last))
          Text(shortDate(last, other: first), style: ChartKit.label),
      ],
    ),
  );
}

/// A value over time as one line. Touch it to read a point.
class TrendChart extends StatelessWidget {
  const TrendChart({
    super.key,
    required this.points,
    required this.format,
    required this.description,
  });

  /// Dots on every point up to this many; then only on the last one.
  static const _maxDots = 20;

  /// At least two, oldest first.
  final List<TrendPoint> points;

  /// The value with its unit, for the tooltip.
  final String Function(double) format;

  /// What a screen reader says instead of the drawing.
  final String description;

  @override
  Widget build(BuildContext context) {
    final first = points.first.at;
    final last = points.last.at;
    double x(DateTime at) => at.difference(first).inMinutes / 1440;
    final y = NiceScale.around(points.map((p) => p.value));

    return Semantics(
      label: description,
      child: ExcludeSemantics(
        child: Column(
          children: [
            SizedBox(
              height: ChartKit.height,
              child: LineChart(
                duration: Duration.zero,
                LineChartData(
                  minX: 0,
                  maxX: x(last) > 0 ? x(last) : 1,
                  minY: y.min,
                  maxY: y.max,
                  gridData: ChartKit.grid(y),
                  borderData: FlBorderData(show: false),
                  titlesData: ChartKit.titles(y, (v) => v.toStringAsFixed(0)),
                  lineTouchData: LineTouchData(
                    touchSpotThreshold: 40,
                    getTouchedSpotIndicator: (_, indexes) => [
                      for (final _ in indexes)
                        TouchedSpotIndicatorData(
                          const FlLine(
                            color: AppColors.textMuted,
                            strokeWidth: 1,
                          ),
                          FlDotData(
                            getDotPainter: (_, _, _, _) =>
                                ChartKit.dot(radius: 6),
                          ),
                        ),
                    ],
                    touchTooltipData: LineTouchTooltipData(
                      fitInsideHorizontally: true,
                      fitInsideVertically: true,
                      getTooltipColor: (_) => ChartKit.tooltipColor,
                      getTooltipItems: (spots) => [
                        for (final s in spots)
                          LineTooltipItem(
                            format(s.y),
                            ChartKit.tooltip,
                            children: [
                              TextSpan(
                                text:
                                    '\n${shortDate(points[s.spotIndex].at, other: last)}',
                                style: ChartKit.tooltipDetail,
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
                  lineBarsData: [
                    LineChartBarData(
                      spots: [for (final p in points) FlSpot(x(p.at), p.value)],
                      color: AppColors.chart,
                      isStrokeCapRound: true,
                      isStrokeJoinRound: true,
                      dotData: FlDotData(
                        checkToShowDot: (spot, bar) =>
                            points.length <= _maxDots || spot == bar.spots.last,
                        getDotPainter: (_, _, _, _) => ChartKit.dot(),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            DateEnds(first: first, last: last),
          ],
        ),
      ),
    );
  }
}
