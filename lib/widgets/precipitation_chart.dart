import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';

import '../controllers/radar_controller.dart';
import '../l10n/l10n.dart';
import '../models/weather_models.dart';
import '../utils/rain_intensity_scale.dart';
import '../utils/weather_utils.dart';
import 'section_header.dart';

/// Layout and axis tuning for the precipitation chart timeline.
abstract final class _PrecipitationChartLayout {
  _PrecipitationChartLayout._();

  static const Duration emptyStatePastExtent = Duration(hours: 1);
  static const Duration emptyStateFutureExtent = Duration(hours: 2);

  /// Aim for roughly this many bottom-axis labels across the visible span.
  static const int bottomAxisTargetSegmentCount = 5;

  /// Do not label more often than this (avoids overlapping ticks on short ranges).
  static const Duration bottomAxisMinLabelInterval = Duration(minutes: 15);

  /// Fixed height for the plot itself so extra header lines never squeeze it.
  static const double chartHeight = 160;
}

class PrecipitationChart extends StatelessWidget {
  final MinutelyForecast forecast;
  final RadarController controller;
  final DateTime localNow;
  final Duration utcOffset;
  final bool isRadarLoading;

  const PrecipitationChart({
    super.key,
    required this.forecast,
    required this.controller,
    required this.localNow,
    this.utcOffset = Duration.zero,
    this.isRadarLoading = false,
  });

  @override
  Widget build(BuildContext context) {
    final nowUtc = DateTime.now().toUtc();
    final nowUtcX = localNow
        .subtract(utcOffset)
        .millisecondsSinceEpoch
        .toDouble();

    final List<FlSpot> spots = [];
    double maxPrecip = 0;

    for (int i = 0; i < forecast.times.length; i++) {
      final time = forecast.times[i];
      final val = forecast.precipitation[i];
      if (val > maxPrecip) maxPrecip = val;
      spots.add(
        FlSpot(
          time.millisecondsSinceEpoch.toDouble(),
          RainIntensityScale.toChartY(val),
        ),
      );
    }

    double baseMinX;
    double baseMaxX;
    if (forecast.times.isNotEmpty) {
      baseMinX = forecast.times.first.millisecondsSinceEpoch.toDouble();
      baseMaxX = forecast.times.last.millisecondsSinceEpoch.toDouble();
    } else {
      baseMinX = nowUtc
          .subtract(_PrecipitationChartLayout.emptyStatePastExtent)
          .millisecondsSinceEpoch
          .toDouble();
      baseMaxX = nowUtc
          .add(_PrecipitationChartLayout.emptyStateFutureExtent)
          .millisecondsSinceEpoch
          .toDouble();
    }

    final maxY = RainIntensityScale.maxChartY(maxPrecip);
    final showNoRainMessage = forecast.times.isNotEmpty && maxPrecip == 0;

    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: const BorderRadius.only(
          bottomLeft: Radius.circular(24),
          bottomRight: Radius.circular(24),
        ),
      ),
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AnimatedBuilder(
            animation: controller,
            builder: (context, child) {
              final hasFrames = controller.frames.isNotEmpty;
              final waitingForFirstRadar = isRadarLoading && !hasFrames;
              return Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SectionHeader(context.l10n.precipitationHeading),
                        if (showNoRainMessage) ...[
                          const SizedBox(height: 2),
                          // A flat line alone reads like missing data; keep it in
                          // the header so it never covers the scrubber or tooltip.
                          Text(
                            context.l10n.noRainExpected,
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(
                                  fontWeight: FontWeight.w600,
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.onSurfaceVariant,
                                ),
                          ),
                        ],
                        if (waitingForFirstRadar) ...[
                          const SizedBox(height: 2),
                          Text(
                            context.l10n.loadingPrecipitation,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.onSurfaceVariant,
                                ),
                          ),
                        ] else if (hasFrames) ...[
                          const SizedBox(height: 2),
                          // The chart moves the radar, which nothing else hints at.
                          Text(
                            context.l10n.chartDragHint,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.onSurfaceVariant,
                                ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (waitingForFirstRadar)
                    IconButton(
                      tooltip: context.l10n.loadingRadar,
                      onPressed: null,
                      icon: SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                      ),
                    )
                  else
                    IconButton(
                      tooltip: controller.isPlaying
                          ? context.l10n.pauseRadar
                          : context.l10n.playRadar,
                      icon: Icon(
                        controller.isPlaying ? Icons.pause : Icons.play_arrow,
                        color: hasFrames
                            ? Theme.of(context).colorScheme.primary
                            : Theme.of(context).colorScheme.onSurfaceVariant
                                .withValues(alpha: 0.38),
                      ),
                      onPressed: hasFrames
                          ? () => controller.togglePlay()
                          : null,
                    ),
                ],
              );
            },
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: _PrecipitationChartLayout.chartHeight,
            child: AnimatedBuilder(
              animation: controller,
              builder: (context, child) {
                var minX = baseMinX;
                var maxX = baseMaxX;
                void widenTo(double x) {
                  minX = math.min(minX, x);
                  maxX = math.max(maxX, x);
                }

                widenTo(nowUtcX);
                if (controller.currentFrame != null) {
                  widenTo(
                    controller.currentFrame!.time.millisecondsSinceEpoch
                        .toDouble(),
                  );
                }
                for (final s in spots) {
                  widenTo(s.x);
                }

                final chartSpots = spots.isEmpty
                    ? <FlSpot>[FlSpot(minX, 0), FlSpot(maxX, 0)]
                    : spots;

                final xSpanMs = (maxX - minX).clamp(1.0, double.infinity);
                final minLabelMs = _PrecipitationChartLayout
                    .bottomAxisMinLabelInterval
                    .inMilliseconds
                    .toDouble();
                final titleIntervalMs = math.max(
                  minLabelMs,
                  (xSpanMs /
                          _PrecipitationChartLayout
                              .bottomAxisTargetSegmentCount)
                      .roundToDouble(),
                );

                return LineChart(
                  LineChartData(
                    lineTouchData: LineTouchData(
                      touchTooltipData: LineTouchTooltipData(
                        getTooltipColor: (touchedSpot) =>
                            Theme.of(context).colorScheme.inverseSurface,
                        tooltipBorderRadius: BorderRadius.circular(8),
                        fitInsideHorizontally: true,
                        fitInsideVertically: true,
                        tooltipPadding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        tooltipMargin: 10,
                        getTooltipItems: (touchedSpots) {
                          return touchedSpots.map((spot) {
                            final time = DateTime.fromMillisecondsSinceEpoch(
                              spot.x.toInt(),
                              isUtc: true,
                            ).add(utcOffset);
                            final timeStr =
                                '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
                            final mmStr = WeatherUtils.formatDecimal(
                              context.l10n,
                              RainIntensityScale.fromChartY(spot.y),
                              1,
                            );
                            return LineTooltipItem(
                              '$timeStr\n',
                              TextStyle(
                                color: Theme.of(context)
                                    .colorScheme
                                    .onInverseSurface
                                    .withValues(alpha: 0.8),
                                fontSize: 10,
                                fontWeight: FontWeight.w500,
                              ),
                              children: [
                                TextSpan(
                                  text: '$mmStr mm/h',
                                  style: TextStyle(
                                    color: Theme.of(context)
                                        .colorScheme
                                    .onInverseSurface,
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            );
                          }).toList();
                        },
                      ),
                      getTouchedSpotIndicator: (barData, spotIndexes) {
                        return spotIndexes.map((index) {
                          return TouchedSpotIndicatorData(
                            FlLine(
                              color: Theme.of(context).colorScheme.primary,
                              dashArray: [4, 4],
                            ),
                            FlDotData(
                              getDotPainter: (spot, percent, barData, index) =>
                                  FlDotCirclePainter(
                                radius: 6,
                                color: Theme.of(context).colorScheme.primary,
                                strokeWidth: 2.5,
                                strokeColor:
                                    Theme.of(context).colorScheme.surface,
                              ),
                            ),
                          );
                        }).toList();
                      },
                      touchCallback:
                          (
                            FlTouchEvent event,
                            LineTouchResponse? touchResponse,
                          ) {
                            if (event is FlPanUpdateEvent ||
                                event is FlPanDownEvent ||
                                event is FlTapDownEvent) {
                              if (touchResponse != null &&
                                  touchResponse.lineBarSpots != null &&
                                  touchResponse.lineBarSpots!.isNotEmpty) {
                                final xMs = touchResponse.lineBarSpots!.first.x
                                    .toInt();
                                // Snap to the nearest plotted timestamp so the scrubber
                                // tracks chart points instead of arbitrary axis pixels.
                                // Falls back to the raw touch time when the series is
                                // empty.
                                final target =
                                    forecast.nearestTimeUtcToMillis(xMs) ??
                                    DateTime.fromMillisecondsSinceEpoch(
                                      xMs,
                                      isUtc: true,
                                    );
                                controller.seekTo(target);
                              }
                            }
                          },
                    ),
                    extraLinesData: ExtraLinesData(
                      horizontalLines: [
                        for (final level in RainIntensity.values)
                          HorizontalLine(
                            y: RainIntensityScale.toChartY(level.minMmPerHour),
                            color: Theme.of(context)
                                .colorScheme
                                .onSurfaceVariant
                                .withValues(alpha: 0.25),
                            strokeWidth: 1,
                            label: HorizontalLineLabel(
                              show: true,
                              alignment: Alignment.topRight,
                              padding: const EdgeInsets.only(bottom: 2),
                              style: Theme.of(context).textTheme.labelSmall
                                  ?.copyWith(
                                    fontSize: 10,
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.onSurfaceVariant,
                                  ),
                              labelResolver: (line) => switch (level) {
                                RainIntensity.light => context.l10n.rainLight,
                                RainIntensity.moderate =>
                                  context.l10n.rainModerate,
                                RainIntensity.heavy => context.l10n.rainHeavy,
                              },
                            ),
                          ),
                      ],
                      verticalLines: [
                        VerticalLine(
                          x: localNow
                              .subtract(utcOffset)
                              .millisecondsSinceEpoch
                              .toDouble(),
                          color: Theme.of(
                            context,
                          ).colorScheme.outline.withValues(alpha: 0.6),
                          strokeWidth: 1.5,
                          dashArray: [3, 3],
                          label: VerticalLineLabel(
                            show: true,
                            alignment: Alignment.topRight,
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.outline,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 9,
                                ),
                            labelResolver: (line) => context.l10n.chartNow,
                          ),
                        ),
                        if (controller.currentFrame != null)
                          VerticalLine(
                            x: controller
                                .currentFrame!
                                .time
                                .millisecondsSinceEpoch
                                .toDouble(),
                            color: Theme.of(context).colorScheme.primary,
                            strokeWidth: 2.5,
                            label: VerticalLineLabel(
                              show: true,
                              alignment: Alignment.topCenter,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.primary,
                                fontWeight: FontWeight.bold,
                                fontSize: 10,
                              ),
                              labelResolver: (line) {
                                final t = controller.currentFrame!.time.add(
                                  utcOffset,
                                );
                                return '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
                              },
                            ),
                          ),
                      ],
                    ),
                    gridData: const FlGridData(show: false),
                    titlesData: FlTitlesData(
                      bottomTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          interval: titleIntervalMs,
                          getTitlesWidget: (value, meta) {
                            // Avoid collision with min/max bounds
                            if (value == meta.min || value == meta.max) {
                              return const SizedBox.shrink();
                            }
                            final diffFromMin = (value - meta.min).abs();
                            final diffFromMax = (value - meta.max).abs();
                            if (diffFromMin < titleIntervalMs * 0.45 ||
                                diffFromMax < titleIntervalMs * 0.45) {
                              return const SizedBox.shrink();
                            }

                            // Convert UTC x-axis value to location local time
                            final time = DateTime.fromMillisecondsSinceEpoch(
                              value.toInt(),
                              isUtc: true,
                            ).add(utcOffset);
                            return SideTitleWidget(
                              meta: meta,
                              space: 6,
                              child: Text(
                                '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}',
                                style: Theme.of(context).textTheme.labelSmall
                                    ?.copyWith(
                                      fontSize: 10,
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurfaceVariant
                                          .withValues(alpha: 0.7),
                                    ),
                              ),
                            );
                          },
                        ),
                      ),
                      // The axis is logarithmic: the Light, Moderate and
                      // Heavy lines say more than mm ticks would.
                      leftTitles: const AxisTitles(),
                      rightTitles: const AxisTitles(
                        
                      ),
                      topTitles: const AxisTitles(
                        
                      ),
                    ),
                    borderData: FlBorderData(show: false),
                    minX: minX,
                    maxX: maxX,
                    minY: 0,
                    maxY: maxY,
                    lineBarsData: [
                      LineChartBarData(
                        spots: chartSpots,
                        isCurved: true,
                        preventCurveOverShooting: true,
                        color: Theme.of(context).colorScheme.primary,
                        barWidth: 3,
                        isStrokeCapRound: true,
                        dotData: const FlDotData(show: false),
                        belowBarData: BarAreaData(
                          show: true,
                          gradient: LinearGradient(
                            colors: [
                              Theme.of(
                                context,
                              ).colorScheme.primary.withValues(alpha: 0.3),
                              Theme.of(
                                context,
                              ).colorScheme.primary.withValues(alpha: 0.0),
                            ],
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
