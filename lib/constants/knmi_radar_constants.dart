/// Tunables for KNMI WMS radar frame discovery and GetFeatureInfo batching.
abstract final class KnmiRadarConstants {
  KnmiRadarConstants._();

  /// The area KNMI's radar covers reliably: the Netherlands, Belgium, western
  /// Germany and northern France. Excludes eastern and south-eastern England
  /// (west of 1.8°E north of 51°N, and the Sussex/Kent coast west of 1.45°E
  /// north of 50.7°N), where KNMI sits at the edge of its composite and misses
  /// rain.
  static bool covers(double lat, double lon) =>
      lat >= 49.0 &&
      lat <= 55.9 &&
      lon >= 0.1 &&
      lon <= 10.8 &&
      !(lat >= 51.0 && lon < 1.8) &&
      !(lat >= 50.7 && lon < 1.45);

  /// The radar's whole area in Web Mercator metres (west, south, east, north),
  /// from the capabilities of `radar_forecast_2.0`.
  static const (double, double, double, double) imageBounds = (
    0,
    6257114,
    1208530,
    7553154,
  );

  /// One image of the whole area. The radar measures squares of 1 km, and a
  /// pixel is about 0.75 km, so a bigger image would show no more.
  static const int imageWidth = 1000;
  static const int imageHeight = 1072;

  /// KNMI looks this far ahead of each measurement.
  static const Duration nowcastLength = Duration(hours: 2);

  /// Time between the images on the map. KNMI has twice as many, but its free
  /// limit counts requests; the rain chart uses them all.
  static const int mapFrameIntervalMinutes = 10;

  /// How far before wall-clock (UTC) “now” to start the radar frame window.
  static const Duration historyLookback = Duration(minutes: 30);

  /// How much of that the map shows, before the first step of the rain series.
  static const Duration shownHistory = Duration(minutes: 25);

  /// Used when GetCapabilities does not specify an interval (typical nowcast is PT5M).
  static const int defaultFrameIntervalMinutes = 5;

  /// Fallback timeline when capabilities fail: step between synthetic frames.
  static const Duration fallbackFrameStep = Duration(minutes: defaultFrameIntervalMinutes);

  /// Fallback: number of frames at [fallbackFrameStep] (2h of nowcast animation).
  static const int fallbackFrameCount = 24;

  /// SharedPreferences TTL alignment for capabilities / GFI cache.
  static const int cacheExpirationIntervalMinutes = defaultFrameIntervalMinutes;
  static const int cacheExpirationDelayMinutes = 1;

  /// Request timeout for KNMI API calls (capabilities, GFI queries).
  static const Duration requestTimeout = Duration(seconds: 15);

  /// How often the open dashboard looks for new data: as often as KNMI makes a
  /// nowcast. What is still fresh comes from the cache, so this is about three
  /// requests to KNMI each time.
  static const Duration dashboardPollInterval = Duration(minutes: 5);
}
