import 'dart:math' as math;

/// How hard it rains, by intensity in mm/h.
enum RainIntensity {
  light('Light', RainIntensityScale.lightMmPerHour),
  moderate('Moderate', RainIntensityScale.moderateMmPerHour),
  heavy('Heavy', RainIntensityScale.heavyMmPerHour);

  const RainIntensity(this.label, this.minMmPerHour);

  /// Text shown next to the level's line on the precipitation chart.
  final String label;

  /// Lowest intensity (mm/h) that counts as this level.
  final double minMmPerHour;
}

/// Maps rain intensity to the precipitation chart's Y axis.
///
/// The axis is logarithmic (`log10(1 + mm/h)`), so drizzle stays visible and
/// a downpour still fits: the Light, Moderate and Heavy lines then always sit
/// at the same height, and the curve shows at a glance how heavy the rain is.
abstract final class RainIntensityScale {
  RainIntensityScale._();

  /// Lower bounds of the levels, in mm/h (Met Office / WMO style bands).
  static const double lightMmPerHour = 0.1;
  static const double moderateMmPerHour = 2.5;
  static const double heavyMmPerHour = 10.0;

  /// The top of the chart when the forecast stays below it, so the Heavy line
  /// is always on screen.
  static const double defaultMaxMmPerHour = 25.0;

  /// Chart Y value for an intensity in mm/h. Negative values count as 0.
  static double toChartY(double mmPerHour) =>
      math.log(1 + math.max(0.0, mmPerHour)) / math.ln10;

  /// Intensity in mm/h for a chart Y value; the inverse of [toChartY].
  static double fromChartY(double y) =>
      math.max(0.0, math.pow(10, y).toDouble() - 1);

  /// Chart Y value for the top of the chart, given the forecast's peak.
  static double maxChartY(double peakMmPerHour) => toChartY(
    math.max(defaultMaxMmPerHour, peakMmPerHour * 1.2),
  );
}
