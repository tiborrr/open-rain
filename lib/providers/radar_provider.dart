import '../domain/models/radar_frame.dart';
import '../domain/models/radar_layer_config.dart';
import '../domain/models/weather_models.dart';
import '../utils/result.dart';

/// KNMI makes a nowcast every 5 minutes. One that was measured longer than
/// [maxAge] ago is worse than the model's forecast.
abstract final class RadarFreshness {
  RadarFreshness._();

  static const Duration maxAge = Duration(minutes: 30);
}

/// Source of radar imagery + optional point precipitation lookups.
///
/// `getLayerConfig` stays synchronous because tile rendering happens during
/// the build phase. Network-bound methods return [Result] so callers cannot
/// silently lose exceptions through async boundaries.
abstract class RadarProvider {
  /// Whether this provider has radar map imagery for ([lat], [lon]).
  bool covers(double lat, double lon) => true;

  /// Whether this provider supplies a radar-derived point precipitation series
  /// for ([lat], [lon]) (as opposed to map imagery only).
  bool hasPointNowcast(double lat, double lon) => false;

  /// Whether [frame] belongs to the provider responsible for ([lat], [lon]).
  bool ownsFrame(RadarFrame frame, double lat, double lon) => covers(lat, lon);

  /// Fetch the current frame timeline, optionally scoped to ([lat], [lon]).
  ///
  /// Implementations must:
  /// * bypass any on-disk cache when [forceRefresh] is true (user-initiated
  ///   reloads cannot keep serving yesterday's frames);
  /// * return no frames when the newest nowcast is older than
  ///   [RadarFreshness.maxAge], so that old rain never looks current.
  Future<Result<List<RadarFrame>>> fetchRadarFrames({
    double? lat,
    double? lon,
    bool forceRefresh = false,
  });

  RadarLayerConfig getLayerConfig(RadarFrame frame);

  /// Optional: pull a precipitation time series for [lat]/[lon] aligned to
  /// the available [frames]. Returns `Ok(null)` when the provider does not
  /// support it. [forceRefresh] skips the saved series.
  Future<Result<MinutelyForecast?>> fetchPrecipitationSeries({
    required double lat,
    required double lon,
    required List<RadarFrame> frames,
    bool forceRefresh = false,
  }) =>
      Future.value(const Result.ok(null));

  /// The last series for [lat]/[lon] from an earlier start, however old, or
  /// `null`. Does not use the network.
  Future<MinutelyForecast?> lastPrecipitationSeries({
    required double lat,
    required double lon,
  }) async => null;

  /// False when the provider refuses the user's own [key].
  Future<bool> acceptsKey(String key) async => true;

  /// Uses the user's own [key] from now on, or none.
  void setApiKey(String? key) {}

  /// Called on a manual refresh, so images that are missing load at once.
  void invalidateCaches() {}

  /// Releases underlying HTTP resources.
  void close() {}
}
