import 'dart:math' as math;

/// How hard it rains, by intensity in mm/h (Met Office / WMO style bands).
/// The chart labels each level's line with a translated name.
enum RainIntensity {
  /// Also what counts as rain in the headline and the alerts.
  light(0.4),
  moderate(2.5),
  heavy(10.0);

  const RainIntensity(this.minMmPerHour);

  /// Lowest intensity (mm/h) that counts as this level.
  final double minMmPerHour;

  /// From here to [light] it is a few drops: no umbrella needed, but not dry.
  static const double dropsMinMmPerHour = 0.1;

  /// Whether it rains, not just a few drops. Rounded like the amounts on screen:
  /// what reads as 0.4 mm/h is rain.
  static bool isRain(double mmPerHour) =>
      (mmPerHour * 10).round() >= (light.minMmPerHour * 10).round();

  /// The level of [mmPerHour]; anything below moderate is light.
  static RainIntensity of(double mmPerHour) =>
      values.lastWhere((l) => mmPerHour >= l.minMmPerHour, orElse: () => light);
}

/// Maps rain intensity to the precipitation chart's Y axis.
///
/// The axis is logarithmic (`log10(1 + mm/h)`), so drizzle stays visible and
/// a downpour still fits. The Light, Moderate and Heavy lines tell how heavy
/// the rain is.
abstract final class RainIntensityScale {
  RainIntensityScale._();

  /// The top of the chart with little rain: up to just above Moderate, so
  /// light rain is more than a flat line.
  static const double lowMaxMmPerHour = 4;

  /// The top of the chart with more rain, just above Heavy.
  static const double highMaxMmPerHour = 25;

  /// Chart Y value for an intensity in mm/h. Negative values count as 0.
  static double toChartY(double mmPerHour) =>
      math.log(1 + math.max(0.0, mmPerHour)) / math.ln10;

  /// Intensity in mm/h for a chart Y value; the inverse of [toChartY].
  static double fromChartY(double y) =>
      math.max(0.0, math.pow(10, y).toDouble() - 1);

  /// Chart Y value for the top of the chart, given the forecast's peak.
  static double maxChartY(double peakMmPerHour) => toChartY(
    peakMmPerHour < RainIntensity.moderate.minMmPerHour
        ? lowMaxMmPerHour
        : math.max(highMaxMmPerHour, peakMmPerHour * 1.2),
  );
}
