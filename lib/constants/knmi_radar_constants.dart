/// Tunables for KNMI WMS radar frame discovery and GetFeatureInfo batching.
abstract final class KnmiRadarConstants {
  KnmiRadarConstants._();

  /// The area KNMI's radar covers: the Netherlands and surroundings.
  static bool covers(double lat, double lon) =>
      lat >= 49.0 && lat <= 55.9 && lon >= 0.1 && lon <= 10.8;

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

  /// Used when GetCapabilities does not specify an interval (typical nowcast is PT5M).
  static const int defaultFrameIntervalMinutes = 5;

  /// Fallback timeline when capabilities fail: step between synthetic frames.
  static const Duration fallbackFrameStep = Duration(minutes: defaultFrameIntervalMinutes);

  /// Fallback: number of frames at [fallbackFrameStep] (2h of nowcast animation).
  static const int fallbackFrameCount = 24;

  /// SharedPreferences TTL alignment for capabilities / GFI cache.
  static const int cacheExpirationIntervalMinutes = defaultFrameIntervalMinutes;
  static const int cacheExpirationDelayMinutes = 1;

  /// GFI allows a limited number of `TIME` values per request (12 steps at 5 min is one hour).
  static const int gfiTimestampsPerRequest = 12;

  /// Half-width of the WMS GetFeatureInfo bbox in degrees (point query around the pin).
  static const double gfiBoundingBoxHalfDeltaDegrees = 0.01;

  /// Request timeout for KNMI API calls (capabilities, GFI queries).
  static const Duration requestTimeout = Duration(seconds: 15);

  /// Background dashboard poll: metadata, frame list, and weather. Kept near KNMI radar
  /// product refresh cadence (~15 min) so we do not re-query capabilities every few minutes
  /// when new tiles are not expected yet. Pull-to-refresh / toolbar refresh still forces reload.
  static const Duration dashboardBackgroundPollInterval = Duration(minutes: 15);
}

