import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';

import '../controllers/radar_controller.dart';
import '../domain/models/rain_outlook.dart';
import '../domain/models/weather_models.dart';
import '../l10n/l10n.dart';
import '../theme.dart';
import '../utils/clock_format.dart';
import '../utils/radar_palette.dart';
import '../utils/rain_intensity_scale.dart';
import '../utils/rain_outlook_text.dart';
import '../utils/weather_units.dart';
import 'section_header.dart';

/// Layout and axis tuning for the precipitation chart timeline.
abstract final class _PrecipitationChartLayout {
  _PrecipitationChartLayout._();

  static const Duration emptyStateFutureExtent = Duration(hours: 2);

  /// The width of a time on the bottom axis with some space around it, and the
  /// height of the axis, before the text scale.
  static const double timeLabelWidth = 48;
  static const double timeLabelWidth12h = 58;
  static const double bottomAxisHeight = 22;

  /// Labels sit on round times: the first of these that gives few enough.
  static const List<Duration> bottomAxisLabelIntervals = [
    Duration(minutes: 15),
    Duration(minutes: 30),
    Duration(hours: 1),
    Duration(hours: 2),
  ];

  /// Fixed height for the plot itself so extra header lines never squeeze it.
  static const double chartHeight = 128;

  /// A flat line needs less.
  static const double dryChartHeight = 78;
}

class PrecipitationChart extends StatelessWidget {
  final MinutelyForecast forecast;
  final RadarController controller;
  final DateTime localNow;
  final Duration utcOffset;
  final bool isRadarLoading;
  final bool hasPointNowcast;

  final WeatherUnits units;

  /// The headline of the dashboard, for screen readers.
  final String? outlookTitle;

  const PrecipitationChart({
    super.key,
    required this.forecast,
    required this.controller,
    required this.localNow,
    this.utcOffset = Duration.zero,
    this.isRadarLoading = false,
    this.hasPointNowcast = true,
    this.outlookTitle,
    this.units = WeatherUnits.metric,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final nowUtc = localNow.subtract(utcOffset);
    // Only what is still ahead counts: an old forecast says nothing.
    final outlook = RainOutlook.from(forecast, nowUtc);
    final points = _upcomingPoints(forecast, nowUtc);
    final peak = math.max(
      points.fold(0.0, (best, point) => math.max(best, point.$2)),
      forecast.intensityAt(nowUtc) ?? 0.0,
    );

    return Container(
      decoration: AppTheme.card(
        context,
        borderRadius: const BorderRadius.vertical(
          bottom: Radius.circular(AppTheme.borderRadius),
        ),
      ),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ListenableBuilder(
            listenable: controller,
            builder: (context, _) => _ChartHeader(
              controller: controller,
              utcOffset: utcOffset,
              isRadarLoading: isRadarLoading,
              hasPointNowcast: hasPointNowcast,
              // A flat line alone reads like missing data.
              isDry: outlook.kind == RainOutlookKind.dry && peak == 0,
            ),
          ),
          const SizedBox(height: 8),
          _ChartSemantics(
            forecast: forecast,
            controller: controller,
            utcOffset: utcOffset,
            units: units,
            summary: l10n.chartSummary(
              outlookTitle ??
                  rainOutlookTitle(
                    l10n,
                    outlook,
                    formatTime: (utc) =>
                        ClockFormat.of(context).time(utc.add(utcOffset)),
                  ),
              units.rainRate(l10n, peak),
            ),
            child: SizedBox(
              height:
                  (peak < RainIntensity.dropsMinMmPerHour
                      ? _PrecipitationChartLayout.dryChartHeight
                      : _PrecipitationChartLayout.chartHeight) +
                  _RainPlot.axisHeight(context),
              child: ListenableBuilder(
                listenable: controller,
                builder: (context, _) => _RainPlot(
                  forecast: forecast,
                  points: points,
                  controller: controller,
                  nowUtc: nowUtc,
                  utcOffset: utcOffset,
                  peak: peak,
                  units: units,
                  canSeekRadar:
                      hasPointNowcast ||
                      controller.frames.any((f) => !f.isMeasured),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// The part of [forecast] from [nowUtc] onward, as `(time, mm/h)` pairs.
  ///
  /// Drops steps that are over and starts the line at [nowUtc] so the chart
  /// moves forward with the clock even between data refreshes.
  static List<(DateTime, double)> _upcomingPoints(
    MinutelyForecast forecast,
    DateTime nowUtc,
  ) {
    final times = forecast.times;
    final precip = forecast.precipitation;
    if (times.isEmpty) return const [];
    final end = forecast.end!;
    if (!end.isAfter(nowUtc)) return const [];

    final next = times.indexWhere((t) => t.isAfter(nowUtc));
    if (next == 0) {
      return [for (var i = 0; i < times.length; i++) (times[i], precip[i])];
    }
    if (next < 0) {
      final last = precip.last;
      return [(nowUtc, last), (end, last)];
    }

    final prevTime = times[next - 1];
    final prevMm = precip[next - 1];
    final startMm = prevTime.isAtSameMomentAs(nowUtc)
        ? prevMm
        : prevMm +
              (precip[next] - prevMm) *
                  (nowUtc.difference(prevTime).inMilliseconds /
                      times[next].difference(prevTime).inMilliseconds);
    return [
      (nowUtc, startMm),
      for (var i = next; i < times.length; i++) (times[i], precip[i]),
    ];
  }
}

/// The heading, with the time of the radar image and the play button.
class _ChartHeader extends StatelessWidget {
  const _ChartHeader({
    required this.controller,
    required this.utcOffset,
    required this.isRadarLoading,
    required this.hasPointNowcast,
    required this.isDry,
  });

  final RadarController controller;
  final Duration utcOffset;
  final bool isRadarLoading;
  final bool hasPointNowcast;
  final bool isDry;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final hasRadar = controller.frames.isNotEmpty && controller.hasImages;
    final canSeekRadar =
        hasRadar &&
        (hasPointNowcast || controller.frames.any((f) => !f.isMeasured));
    final isWaiting = isRadarLoading && controller.frames.isEmpty;
    // The chart moves the radar when the radar looks ahead too.
    final note = isWaiting
        ? (hasPointNowcast ? l10n.loadingPrecipitation : l10n.loadingRadar)
        : (canSeekRadar ? l10n.chartDragHint : l10n.chartDragAmountHint);

    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionHeader(l10n.precipitationHeading),
              if (isDry) ...[
                const SizedBox(height: 2),
                Text(
                  l10n.noRainExpected,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
              const SizedBox(height: 2),
              Text(
                note,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        // Not on the chart's line: the line would run through it, and it
        // would cover "now".
        if (controller.currentFrame case final frame? when hasRadar)
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                ClockFormat.of(context).time(frame.time.add(utcOffset)),
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: colors.primary,
                ),
              ),
              // The heading needs the width when the text is large.
              if (MediaQuery.textScalerOf(context).scale(10) <= 13)
                Text(
                  frame.isMeasured ? l10n.radarMeasured : l10n.radarForecast,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
            ],
          ),
        if (isWaiting)
          IconButton(
            tooltip: l10n.loadingRadar,
            onPressed: null,
            icon: SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: colors.primary,
              ),
            ),
          )
        else if (!controller.hasImages)
          // As high as the button, or the chart would jump.
          const SizedBox(height: kMinInteractiveDimension)
        else
          IconButton(
            tooltip: controller.isPlaying ? l10n.pauseRadar : l10n.playRadar,
            icon: controller.isWaiting
                ? SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: colors.primary,
                      semanticsLabel: l10n.loadingRadar,
                    ),
                  )
                : Icon(controller.isPlaying ? Icons.pause : Icons.play_arrow),
            color: colors.primary,
            onPressed: hasRadar ? controller.togglePlay : null,
          ),
      ],
    );
  }
}

/// The rain line, with the present and the radar's time as vertical lines.
class _RainPlot extends StatelessWidget {
  const _RainPlot({
    required this.forecast,
    required this.points,
    required this.controller,
    required this.nowUtc,
    required this.utcOffset,
    required this.peak,
    required this.units,
    required this.canSeekRadar,
  });

  final MinutelyForecast forecast;
  final List<(DateTime, double)> points;
  final RadarController controller;
  final DateTime nowUtc;
  final Duration utcOffset;
  final double peak;
  final WeatherUnits units;
  final bool canSeekRadar;

  static double axisHeight(BuildContext context) => MediaQuery.textScalerOf(
    context,
  ).scale(_PrecipitationChartLayout.bottomAxisHeight);

  static double _x(DateTime utc) => utc.millisecondsSinceEpoch.toDouble();

  static DateTime _timeAt(double x) =>
      DateTime.fromMillisecondsSinceEpoch(x.toInt(), isUtc: true);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final shown = [
      nowUtc,
      for (final (time, _) in points) time,
      if (points.isEmpty) ...[
        if (controller.frames.lastOrNull?.time case final last?
            when last.isAfter(nowUtc))
          last,
        nowUtc.add(_PrecipitationChartLayout.emptyStateFutureExtent),
      ],
    ].map(_x);
    final minX = shown.reduce(math.min);
    final maxX = shown.reduce(math.max);

    final chart = LayoutBuilder(
      builder: (context, constraints) => LineChart(
        // Between two gradients, Flutter blurs the sharp edges of the colours:
        // they would flicker at every step of the radar.
        duration: Duration.zero,
        LineChartData(
          minX: minX,
          maxX: maxX,
          minY: 0,
          maxY: RainIntensityScale.maxChartY(peak),
          lineTouchData: _touch(context),
          extraLinesData: _lines(
            context,
            constraints.maxWidth / math.max(maxX - minX, 1),
            minX,
          ),
          titlesData: _axis(context, maxX - minX, constraints.maxWidth),
          gridData: const FlGridData(show: false),
          borderData: FlBorderData(show: false),
          lineBarsData: [
            LineChartBarData(
              spots: points.isEmpty
                  ? [FlSpot(minX, 0), FlSpot(maxX, 0)]
                  : [
                      for (final (time, mm) in points)
                        FlSpot(_x(time), RainIntensityScale.toChartY(mm)),
                    ],
              isCurved: true,
              preventCurveOverShooting: true,
              // Neutral, so it stands out from every colour below it.
              color: colors.onSurfaceVariant,
              barWidth: 2,
              isStrokeCapRound: true,
              dotData: const FlDotData(show: false),
              belowBarData: BarAreaData(
                show: true,
                gradient: _fill(RadarPalette.of(theme.brightness)),
              ),
            ),
          ],
        ),
      ),
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: chart),
        const SizedBox(width: 6),
        _buildLevels(context),
      ],
    );
  }

  /// The map's colours, each from the height of the amount it starts at.
  LinearGradient _fill(RadarPalette palette) {
    // The chart stretches this from the baseline to the highest point.
    final top = RainIntensityScale.toChartY(
      points.fold(0.0, (best, point) => math.max(best, point.$2)),
    );
    final bands = [
      for (final (i, (from, color)) in palette.legend.indexed)
        // The first colour starts at the baseline, so no gap is left there.
        if (i == 0)
          (0.0, color)
        else if (RainIntensityScale.toChartY(from) case final y when y < top)
          (y / top, color),
    ];
    return LinearGradient(
      begin: Alignment.bottomCenter,
      end: Alignment.topCenter,
      // Each colour from its start to the next one: sharp edges, as in the
      // legend.
      colors: [
        for (final (_, color) in bands) ...[color, color],
      ],
      stops: [
        for (final (i, (start, _)) in bands.indexed) ...[
          start,
          i + 1 < bands.length ? bands[i + 1].$1 : 1.0,
        ],
      ],
    );
  }

  /// The names of the horizontal lines, next to the plot: on it, the rain
  /// would run through them.
  Widget _buildLevels(BuildContext context) {
    final l10n = context.l10n;
    final style = _labelStyle(context);
    final maxY = RainIntensityScale.maxChartY(peak);
    final palette = RadarPalette.of(Theme.of(context).brightness);
    return Padding(
      padding: EdgeInsets.only(bottom: axisHeight(context)),
      child: Stack(
        children: [
          for (final level in RainIntensity.values)
            if (RainIntensityScale.toChartY(level.minMmPerHour) case final y
                when y < maxY)
              Align(
                alignment: Alignment(-1, 1 - 2 * y / maxY),
                widthFactor: 1,
                // [Align] keeps the text inside; this puts its middle on the
                // line.
                child: FractionalTranslation(
                  translation: Offset(0, 0.5 - y / maxY),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // The map's colour for this much rain.
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: palette.colorOf(level.minMmPerHour),
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        switch (level) {
                          RainIntensity.light => l10n.rainLight,
                          RainIntensity.moderate => l10n.rainModerate,
                          RainIntensity.heavy => l10n.rainHeavy,
                        },
                        style: style,
                        textScaler: TextScaler.noScaling,
                      ),
                    ],
                  ),
                ),
              ),
        ],
      ),
    );
  }

  /// Scaled here, as the chart does not scale its own labels.
  static TextStyle? _labelStyle(BuildContext context) {
    final theme = Theme.of(context);
    return theme.textTheme.labelSmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
      fontSize: MediaQuery.textScalerOf(
        context,
      ).clamp(maxScaleFactor: 1.6).scale(11),
    );
  }

  /// Dragging shows the amount and moves the radar.
  LineTouchData _touch(BuildContext context) {
    final l10n = context.l10n;
    final colors = Theme.of(context).colorScheme;
    final clock = ClockFormat.of(context);
    return LineTouchData(
      touchTooltipData: LineTouchTooltipData(
        getTooltipColor: (_) => colors.inverseSurface,
        tooltipBorderRadius: BorderRadius.circular(8),
        fitInsideHorizontally: true,
        fitInsideVertically: true,
        tooltipPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        tooltipMargin: 10,
        getTooltipItems: (spots) => [
          for (final spot in spots)
            LineTooltipItem(
              '${clock.time(_timeAt(spot.x).add(utcOffset))}\n',
              TextStyle(
                color: colors.onInverseSurface.withValues(alpha: 0.8),
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
              children: [
                TextSpan(
                  text: units.rainRate(
                    l10n,
                    RainIntensityScale.fromChartY(spot.y),
                  ),
                  style: TextStyle(
                    color: colors.onInverseSurface,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
        ],
      ),
      getTouchedSpotIndicator: (_, indexes) => [
        for (final _ in indexes)
          TouchedSpotIndicatorData(
            FlLine(color: colors.onSurface, dashArray: [4, 4]),
            FlDotData(
              getDotPainter: (_, _, _, _) => FlDotCirclePainter(
                radius: 6,
                color: colors.primary,
                strokeWidth: 2.5,
                strokeColor: colors.surface,
              ),
            ),
          ),
      ],
      touchCallback: (event, response) {
        if (!controller.hasImages || !canSeekRadar) {
          return;
        }
        // Not the first touch: that may be the start of a scroll.
        if (event is! FlPanUpdateEvent &&
            event is! FlTapUpEvent &&
            event is! FlLongPressMoveUpdate) {
          return;
        }
        final spot = response?.lineBarSpots?.firstOrNull;
        if (spot == null) return;
        // To a time in the series, so the radar follows the chart's points.
        final target = points.isNotEmpty
            ? (forecast.nearestTimeUtcToMillis(spot.x.toInt()) ??
                  _timeAt(spot.x))
            : _timeAt(spot.x);
        controller.seekTo(target.isBefore(nowUtc) ? nowUtc : target);
      },
    );
  }

  ExtraLinesData _lines(BuildContext context, double pixelsPerMs, double minX) {
    final l10n = context.l10n;
    final colors = Theme.of(context).colorScheme;
    final labelStyle = _labelStyle(context);
    // While the radar shows the present, the line of now is enough.
    final frame = controller.hasImages && !controller.followsNow
        ? controller.currentFrame
        : null;
    // No label where the radar's line would run through it.
    final gap = frame == null
        ? double.infinity
        : (_x(frame.time) - _x(nowUtc)) * pixelsPerMs;
    return ExtraLinesData(
      horizontalLines: [
        for (final level in RainIntensity.values)
          if (RainIntensityScale.toChartY(level.minMmPerHour) <
              RainIntensityScale.maxChartY(peak))
            HorizontalLine(
              y: RainIntensityScale.toChartY(level.minMmPerHour),
              color: colors.onSurfaceVariant.withValues(alpha: 0.25),
              strokeWidth: 1,
            ),
      ],
      verticalLines: [
        VerticalLine(
          x: _x(nowUtc),
          color: colors.outline,
          strokeWidth: 1.5,
          dashArray: [3, 3],
          label: VerticalLineLabel(
            show: gap < 0 || gap > 40,
            alignment: Alignment.topRight,
            padding: const EdgeInsets.only(left: 5, bottom: 6),
            style: labelStyle?.copyWith(fontWeight: FontWeight.bold),
            labelResolver: (_) => l10n.chartNow,
          ),
        ),
        // The past is not on the chart, only on the radar.
        if (frame != null && _x(frame.time) >= minX)
          VerticalLine(
            x: _x(frame.time),
            // Not blue: it runs through the colours of the rain.
            color: colors.onSurface,
            strokeWidth: 2.5,
          ),
      ],
    );
  }

  /// Only clock times. The axis for the amounts is logarithmic: the Light,
  /// Moderate and Heavy lines say more than numbers would.
  FlTitlesData _axis(BuildContext context, double spanMs, double width) {
    final theme = Theme.of(context);
    final clock = ClockFormat.of(context);
    final labelWidth = MediaQuery.textScalerOf(context).scale(
      clock.use24Hour
          ? _PrecipitationChartLayout.timeLabelWidth
          : _PrecipitationChartLayout.timeLabelWidth12h,
    );
    final interval = _PrecipitationChartLayout.bottomAxisLabelIntervals
        .map((d) => d.inMilliseconds.toDouble())
        .firstWhere(
          (ms) => spanMs / ms * labelWidth <= width,
          orElse: () => math.max(spanMs, 1),
        );
    return FlTitlesData(
      leftTitles: const AxisTitles(),
      rightTitles: const AxisTitles(),
      topTitles: const AxisTitles(),
      bottomTitles: AxisTitles(
        sideTitles: SideTitles(
          showTitles: true,
          reservedSize: axisHeight(context),
          interval: interval,
          getTitlesWidget: (value, meta) {
            // Too close to the edge to fit.
            if (value - meta.min < interval * 0.25 ||
                meta.max - value < interval * 0.25) {
              return const SizedBox.shrink();
            }
            return SideTitleWidget(
              meta: meta,
              space: 6,
              child: Text(
                clock.time(_timeAt(value).add(utcOffset)),
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Says what the chart shows, and lets screen readers move the radar in time
/// like a slider. Dragging over the plot is the only other way.
class _ChartSemantics extends StatelessWidget {
  const _ChartSemantics({
    required this.forecast,
    required this.controller,
    required this.utcOffset,
    required this.units,
    required this.summary,
    required this.child,
  });

  final MinutelyForecast forecast;
  final RadarController controller;
  final Duration utcOffset;
  final WeatherUnits units;
  final String summary;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      child: child,
      builder: (context, child) {
        if (controller.currentFrame == null || !controller.hasImages) {
          return Semantics(
            label: summary,
            excludeSemantics: true,
            child: child,
          );
        }
        final index = controller.currentIndex;
        return Semantics(
          slider: true,
          label: summary,
          hint: context.l10n.radarTimeControl,
          value: _valueAt(context, index),
          increasedValue: _valueAt(context, index + 1),
          decreasedValue: _valueAt(context, index - 1),
          onIncrease: () => controller.step(1),
          onDecrease: () => controller.step(-1),
          excludeSemantics: true,
          child: child,
        );
      },
    );
  }

  String _valueAt(BuildContext context, int index) {
    final frames = controller.frames;
    final time = frames[index.clamp(0, frames.length - 1)].time;
    final clock = ClockFormat.of(context).time(time.add(utcOffset));
    final intensity = forecast.intensityAt(time);
    // The radar also shows what was measured before the series starts.
    return intensity == null
        ? clock
        : context.l10n.radarTimeValue(
            clock,
            units.rainRate(context.l10n, intensity),
          );
  }
}
