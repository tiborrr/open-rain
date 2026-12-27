import '../domain/models/radar_frame.dart';
import '../domain/models/radar_layer_config.dart';
import '../domain/models/weather_models.dart';
import '../providers/radar_provider.dart';
import '../utils/result.dart';
import 'opera_radar_service.dart';

/// Selects between a regional high-resolution [primary] radar provider (KNMI,
/// with 2-hour future nowcast and point series) and a secondary [fallback]
/// provider (EUMETNET OPERA, for the UK and Ireland including London).
class CompositeRadarProvider extends RadarProvider {
  CompositeRadarProvider({
    required RadarProvider primary,
    required RadarProvider fallback,
  }) : _primary = primary,
       _fallback = fallback;

  final RadarProvider _primary;
  final RadarProvider _fallback;

  RadarProvider _providerFor(double? lat, double? lon) {
    if (lat != null && lon != null && !_primary.covers(lat, lon)) {
      return _fallback;
    }
    return _primary;
  }

  @override
  bool covers(double lat, double lon) =>
      _primary.covers(lat, lon) || _fallback.covers(lat, lon);

  @override
  bool hasPointNowcast(double lat, double lon) =>
      _primary.covers(lat, lon)
      ? _primary.hasPointNowcast(lat, lon)
      : _fallback.hasPointNowcast(lat, lon);

  @override
  bool ownsFrame(RadarFrame frame, double lat, double lon) =>
      _providerFor(lat, lon).ownsFrame(frame, lat, lon);

  @override
  Future<Result<List<RadarFrame>>> fetchRadarFrames({
    double? lat,
    double? lon,
    bool forceRefresh = false,
  }) => _providerFor(lat, lon).fetchRadarFrames(
    lat: lat,
    lon: lon,
    forceRefresh: forceRefresh,
  );

  @override
  RadarLayerConfig getLayerConfig(RadarFrame frame) =>
      OperaRadarService.handlesFrame(frame)
      ? _fallback.getLayerConfig(frame)
      : _primary.getLayerConfig(frame);

  @override
  Future<Result<MinutelyForecast?>> fetchPrecipitationSeries({
    required double lat,
    required double lon,
    required List<RadarFrame> frames,
    bool forceRefresh = false,
  }) => _providerFor(lat, lon).fetchPrecipitationSeries(
    lat: lat,
    lon: lon,
    frames: frames,
    forceRefresh: forceRefresh,
  );

  @override
  Future<MinutelyForecast?> lastPrecipitationSeries({
    required double lat,
    required double lon,
  }) => _providerFor(lat, lon).lastPrecipitationSeries(lat: lat, lon: lon);

  @override
  Future<bool> acceptsKey(String key) => _primary.acceptsKey(key);

  @override
  void setApiKey(String? key) => _primary.setApiKey(key);

  @override
  void invalidateCaches() {
    _primary.invalidateCaches();
    _fallback.invalidateCaches();
  }

  @override
  void close() {
    _primary.close();
    _fallback.close();
  }
}
