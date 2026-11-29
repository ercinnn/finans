import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../engine/forecast.dart';

/// Günlük gün sonu bakiyesi. İki seri: tahminler dahil (düz, ana renk) ve
/// yalnız kesin kalemler (kesikli, gri). Sıfır ve güvenlik nakdi referans çizgileri.
class BalanceChart extends StatelessWidget {
  const BalanceChart({super.key, required this.forecast, this.days, this.height = 260, this.showKnown = true});

  final Forecast forecast;
  final int? days;
  final double height;
  final bool showKnown;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fin = context.fin;
    final pts = days == null ? forecast.days : forecast.days.take(days!).toList();
    if (pts.length < 2) return SizedBox(height: height);

    final main = theme.colorScheme.primary;
    final known = theme.colorScheme.outline;
    final grid = theme.colorScheme.outlineVariant.withValues(alpha: 0.5);
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, fontSize: 11);

    double tl(int k) => k / 100;
    var minY = 0.0, maxY = 0.0;
    for (final p in pts) {
      minY = math.min(minY, math.min(tl(p.balance), showKnown ? tl(p.knownBalance) : double.infinity));
      maxY = math.max(maxY, math.max(tl(p.balance), showKnown ? tl(p.knownBalance) : -double.infinity));
    }
    maxY = math.max(maxY, tl(forecast.safetyBuffer));
    final span = (maxY - minY).abs() < 1 ? 1000.0 : maxY - minY;
    final step = _niceStep(span / 4);
    minY = (minY / step).floor() * step;
    maxY = (maxY / step).ceil() * step;

    final first = pts.first.date;
    double x(DateTime d) => d.difference(first).inDays.toDouble();
    final labelEvery = (pts.length / 6).ceil().clamp(1, 1000).toDouble();

    LineChartBarData series(List<FlSpot> spots, Color c, {List<int>? dash}) =>
        LineChartBarData(spots: spots, color: c, barWidth: 2, isCurved: false, dashArray: dash, dotData: const FlDotData(show: false));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 16,
          children: [
            _legend(main, 'Tahminler dahil', muted),
            if (showKnown) _legend(known, 'Yalnız kesin kalemler', muted, dashed: true),
            if (forecast.safetyBuffer > 0) _legend(fin.warning, 'Güvenlik nakdi', muted, dashed: true),
          ],
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: height,
          child: LineChart(
            LineChartData(
              minX: 0,
              maxX: x(pts.last.date),
              minY: minY,
              maxY: maxY,
              clipData: const FlClipData.all(),
              gridData: FlGridData(
                drawVerticalLine: false,
                horizontalInterval: step,
                getDrawingHorizontalLine: (_) => FlLine(color: grid, strokeWidth: 1),
              ),
              borderData: FlBorderData(show: false),
              extraLinesData: ExtraLinesData(
                horizontalLines: [
                  HorizontalLine(y: 0, color: fin.expense.withValues(alpha: 0.7), strokeWidth: 1),
                  if (forecast.safetyBuffer > 0)
                    HorizontalLine(
                      y: tl(forecast.safetyBuffer),
                      color: fin.warning.withValues(alpha: 0.8),
                      strokeWidth: 1,
                      dashArray: [4, 4],
                    ),
                ],
              ),
              titlesData: FlTitlesData(
                topTitles: const AxisTitles(),
                rightTitles: const AxisTitles(),
                leftTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 64,
                    interval: step,
                    getTitlesWidget: (v, meta) => SideTitleWidget(
                      meta: meta,
                      child: Text(moneyCompact((v * 100).round()), style: muted),
                    ),
                  ),
                ),
                bottomTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 26,
                    interval: labelEvery,
                    getTitlesWidget: (v, meta) {
                      if (v == meta.max && v % labelEvery != 0) return const SizedBox.shrink();
                      final d = first.add(Duration(days: v.round()));
                      return SideTitleWidget(
                        meta: meta,
                        child: Text(dateShort(d), style: muted),
                      );
                    },
                  ),
                ),
              ),
              lineTouchData: LineTouchData(
                getTouchedSpotIndicator: (bar, idx) => [
                  for (final _ in idx)
                    TouchedSpotIndicatorData(
                      FlLine(color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.4), strokeWidth: 1),
                      FlDotData(
                        getDotPainter: (s, p, b, i) =>
                            FlDotCirclePainter(radius: 4, color: b.color ?? main, strokeWidth: 2, strokeColor: theme.colorScheme.surface),
                      ),
                    ),
                ],
                touchTooltipData: LineTouchTooltipData(
                  getTooltipColor: (_) => theme.colorScheme.inverseSurface,
                  maxContentWidth: 220,
                  fitInsideHorizontally: true,
                  fitInsideVertically: true,
                  getTooltipItems: (spots) {
                    final style = TextStyle(color: theme.colorScheme.onInverseSurface, fontSize: 12);
                    return [
                      for (var i = 0; i < spots.length; i++)
                        LineTooltipItem(
                          '${i == 0 ? '${dateTr(first.add(Duration(days: spots[i].x.round())))}\n' : ''}'
                          '${spots[i].barIndex == 0 ? 'Tahminli' : 'Kesin'}: ${money((spots[i].y * 100).round())}',
                          style,
                        ),
                    ];
                  },
                ),
              ),
              lineBarsData: [
                series([for (final p in pts) FlSpot(x(p.date), tl(p.balance))], main),
                if (showKnown) series([for (final p in pts) FlSpot(x(p.date), tl(p.knownBalance))], known, dash: [5, 4]),
              ],
            ),
          ),
        ),
      ],
    );
  }

  static double _niceStep(double raw) {
    if (raw <= 0) return 1;
    final mag = math.pow(10, (math.log(raw) / math.ln10).floor()).toDouble();
    final n = raw / mag;
    final nice = n <= 1 ? 1 : (n <= 2 ? 2 : (n <= 5 ? 5 : 10));
    return nice * mag;
  }

  Widget _legend(Color c, String label, TextStyle? style, {bool dashed = false}) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      SizedBox(
        width: 18,
        height: 2,
        child: dashed
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: ColoredBox(color: c)),
                  const SizedBox(width: 3),
                  Expanded(child: ColoredBox(color: c)),
                ],
              )
            : ColoredBox(color: c),
      ),
      const SizedBox(width: 6),
      Text(label, style: style),
    ],
  );
}
