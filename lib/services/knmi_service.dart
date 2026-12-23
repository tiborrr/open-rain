import 'dart:math' show Point;

import 'package:flutter/foundation.dart';
import 'package:flutter_map/flutter_map.dart';

import '../constants/knmi_radar_constants.dart';
import '../models/radar_frame.dart';
import '../models/radar_layer_config.dart';
import '../models/weather_models.dart';
import '../providers/radar_provider.dart';
import '../utils/cache_store.dart';
import '../utils/knmi_api_client.dart';
import '../utils/radar_image.dart';
import '../utils/result.dart';
import 'knmi_capabilities.dart';
import 'knmi_gfi.dart';

/// KNMI WMS radar provider.
///
/// Responsibilities split out so this file stays small:
/// * HTTP/quota: [KnmiApiClient]
/// * JSON+expiry caching: [CacheStore]
/// * `GetCapabilities` XML parsing: [KnmiCapabilities]
/// * `GetFeatureInfo` JSON parsing: [KnmiGfi]
///
/// What lives here: dataset URL composition, fallback frame timeline, and
/// chunked GFI orchestration. Returns [Result] from every async path so
/// callers cannot drop exceptions silently.
class KNMIService implements RadarProvider {
  KNMIService({
    String? wmsApiKey,
    KnmiApiClient? apiClient,
    CacheStore? cacheStore,
  })  : _wmsApiKey = _sanitizeKey(wmsApiKey),
        _client = apiClient ?? KnmiApiClient(),
        _cache = cacheStore ?? CacheStore();

  static const String _authenticatedHost =
      'https://api.dataplatform.knmi.nl/wms/adaguc-server';
  static const String _anonymousHost =
      'https://anonymous.api.dataplatform.knmi.nl/wms/adaguc-server';

  String? _wmsApiKey;
  String? get wmsApiKey => _wmsApiKey;
  final KnmiApiClient _client;
  final CacheStore _cache;

  String get _baseHost =>
      _wmsApiKey != null ? _authenticatedHost : _anonymousHost;

  Map<String, String>? get _authHeaders =>
      _wmsApiKey != null ? {'Authorization': _wmsApiKey!} : null;

  /// Update the active API key at runtime.
  ///
  /// `null` or empty value switches back to the anonymous endpoint.
  void setWmsApiKey(String? key) {
    _wmsApiKey = _sanitizeKey(key);
    _client.resetFallback();
  }

  /// False when KNMI refuses [key]. True when it works, and also when KNMI
  /// cannot be reached to tell.
  Future<bool> acceptsKey(String key) => _client.acceptsKey(
        Uri.parse('$_authenticatedHost$_capabilitiesQuery'),
        key.trim(),
      );

  static const String _capabilitiesQuery =
      '?SERVICE=WMS&REQUEST=GetCapabilities&DATASET=radar_forecast_2.0';

  @override
  void invalidateCaches() => RadarImageCache.instance.refreshes++;

  /// Closes the underlying HTTP client.
  void close() {
    _client.close();
  }

  static String? _sanitizeKey(String? key) {
    final trimmed = key?.trim();
    if (trimmed == null || trimmed.isEmpty) {
      return null;
    }
    return trimmed;
  }

  // ---------------------------------------------------------------------------
  // Frame discovery
  // ---------------------------------------------------------------------------

  static const String _capabilitiesCacheKey = 'knmi_wms_capabilities_times';

  @override
  Future<Result<List<RadarFrame>>> fetchRadarFrames({
    bool forceRefresh = false,
  }) async {
    try {
      var times = await _discoverAvailableTimes(forceRefresh: forceRefresh);
      if (_isTimesStale(times)) {
        // Cached entry still within its wall-clock TTL but its newest frame
        // is already outside the usable window — the KNMI tile server will
        // 404 on those TIME values. Nuke the cache and retry once.
        await _cache.invalidate(_capabilitiesCacheKey);
        times = await _discoverAvailableTimes(forceRefresh: true);
      }
      if (times.isNotEmpty) {
        return Result.ok(
          _frames(
            times,
            issuedAt: times.last.subtract(KnmiRadarConstants.nowcastLength),
          ),
        );
      }
    } catch (e) {
      debugPrint('KNMI WMS: capabilities discovery failed: $e');
    }

    return Result.ok(_fallbackFrames());
  }

  bool _isTimesStale(List<DateTime> times) {
    if (times.isEmpty) return false;
    final newest = times.reduce((a, b) => a.isAfter(b) ? a : b);
    return DateTime.now().toUtc().difference(newest) >
        RadarFreshness.maxAge;
  }

  List<RadarFrame> _fallbackFrames() {
    final stepMinutes = KnmiRadarConstants.fallbackFrameStep.inMinutes;
    final now = DateTime.now().toUtc();
    final alignedNow = DateTime.utc(
      now.year,
      now.month,
      now.day,
      now.hour,
      (now.minute ~/ stepMinutes) * stepMinutes,
    );
    final start = alignedNow.subtract(KnmiRadarConstants.historyLookback);
    return _frames([
      for (var i = 0; i < KnmiRadarConstants.fallbackFrameCount; i++)
        start.add(Duration(minutes: i * stepMinutes)),
    ], issuedAt: alignedNow);
  }

  /// The frames for [times]. What is over by [issuedAt] was measured and does
  /// not change any more; the rest comes from the nowcast of [issuedAt].
  static List<RadarFrame> _frames(
    List<DateTime> times, {
    required DateTime issuedAt,
  }) => [
    for (final t in times)
      RadarFrame(
        frameId: _formatTime(t),
        time: t,
        issuedAt: t.isBefore(issuedAt) ? t : issuedAt,
      ),
  ];

  /// The coming hour, which KNMI answers in one request. For the rain alerts.
  static List<RadarFrame> nextHour(DateTime nowUtc) {
    const step = KnmiRadarConstants.defaultFrameIntervalMinutes;
    final start = DateTime.utc(
      nowUtc.year,
      nowUtc.month,
      nowUtc.day,
      nowUtc.hour,
      nowUtc.minute ~/ step * step,
    );
    return _frames([
      for (var i = 0; i < KnmiRadarConstants.gfiTimestampsPerRequest; i++)
        start.add(Duration(minutes: i * step)),
    ], issuedAt: start);
  }

  Future<List<DateTime>> _discoverAvailableTimes({
    bool forceRefresh = false,
  }) async {
    final raw = await _cache.getOrFetch(
      key: _capabilitiesCacheKey,
      forceRefresh: forceRefresh,
      expiresAt: CacheExpiration.alignedNext(
        KnmiRadarConstants.cacheExpirationIntervalMinutes,
        KnmiRadarConstants.cacheExpirationDelayMinutes,
      ),
      fetch: () async {
        final uri = Uri.parse('$_baseHost$_capabilitiesQuery');
        final response = await _client.get(uri, headers: _authHeaders);
        return switch (response) {
          KnmiSuccess(:final response) => [
              for (final t in KnmiCapabilities.computeFrameTimes(
                response.body,
                nowUtc: DateTime.now().toUtc(),
              ))
                t.toIso8601String(),
            ],
          _ => throw Exception('GetCapabilities failed: $response'),
        };
      },
    );
    if (raw is! List) return const [];
    return [for (final t in raw) DateTime.parse(t.toString())];
  }

  static String _formatTime(DateTime time) =>
      '${time.toIso8601String().split('.').first}Z';

  // ---------------------------------------------------------------------------
  // GFI precipitation series
  // ---------------------------------------------------------------------------

  @override
  Future<Result<MinutelyForecast?>> fetchPrecipitationSeries({
    required double lat,
    required double lon,
    required List<RadarFrame> frames,
  }) async {
    if (frames.isEmpty) return const Result.ok(null);
    // Outside the radar's reach "no rain" would mean "not measured".
    if (!KnmiRadarConstants.covers(lat, lon)) return const Result.ok(null);

    // One entry per place: with the frame times in the key, every new set of
    // frames would leave an old entry behind.
    final cacheKey = 'knmi_precip_'
        '${lat.toStringAsFixed(4)}_${lon.toStringAsFixed(4)}'
        // Only the coming hour, for the alerts: too short for the chart.
        '${frames.length > KnmiRadarConstants.gfiTimestampsPerRequest ? '' : '_hour'}';

    try {
      final cached = await _cache.getOrFetchDated(
        key: cacheKey,
        expiresAt: CacheExpiration.alignedNext(
          KnmiRadarConstants.cacheExpirationIntervalMinutes,
          KnmiRadarConstants.cacheExpirationDelayMinutes,
        ),
        fetch: () => _fetchGfiSeriesRaw(lat: lat, lon: lon, frames: frames),
      );
      final series = KnmiGfi.parseSeries(cached.data);
      if (series == null) return const Result.ok(null);
      return Result.ok(
        MinutelyForecast(
          times: series.times,
          precipitation: series.precipitation,
          isRadar: true,
          fetchedAt: cached.savedAt.toUtc(),
        ),
      );
    } on Exception catch (e) {
      return Result.err(e);
    } catch (e) {
      return Result.err(Exception(e.toString()));
    }
  }

  Future<dynamic> _fetchGfiSeriesRaw({
    required double lat,
    required double lon,
    required List<RadarFrame> frames,
  }) async {
    final headers = <String, String>{
      'Accept': 'application/json',
      // ignore: use_null_aware_elements -- map-value null guard, not a key.
      if (_wmsApiKey != null) 'Authorization': _wmsApiKey!,
    };

    // The chunks go out together (the client still spaces them by its rate
    // limit) rather than one after the other: KNMI's anonymous server takes
    // seconds per request.
    const chunkSize = KnmiRadarConstants.gfiTimestampsPerRequest;
    Future<KnmiResult> fetch(List<RadarFrame> chunk) async {
      final uri = _buildGfiUri(lat: lat, lon: lon, chunk: chunk);
      final result = await _client.get(uri, headers: headers);
      return result is KnmiError
          ? await _client.get(uri, headers: headers)
          : result;
    }

    final results = await Future.wait([
      for (var i = 0; i < frames.length; i += chunkSize)
        fetch(frames.skip(i).take(chunkSize).toList()),
    ]);

    final mergedData = <String, dynamic>{};
    // The first chunk holds the present. Up to a missing chunk the series is
    // good; after it there would be a hole that looks dry.
    chunks:
    for (final result in results) {
      switch (result) {
        case KnmiSuccess(:final response):
          if (KnmiGfi.decodeBody(response) case [{'data': final Map<dynamic, dynamic> data}, ...]) {
            mergedData.addAll(Map<String, dynamic>.from(data));
          }
        case KnmiQuotaExceeded():
          break chunks;
        case KnmiError(:final statusCode, :final body):
          debugPrint('KNMI WMS GFI Error: $statusCode $body');
          break chunks;
      }
    }

    if (mergedData.isEmpty) return null;
    return [
      {'data': mergedData},
    ];
  }

  Uri _buildGfiUri({
    required double lat,
    required double lon,
    required List<RadarFrame> chunk,
  }) {
    const delta = KnmiRadarConstants.gfiBoundingBoxHalfDeltaDegrees;
    // About 1 km, like the radar's own grid: KNMI needs no exact position.
    lat = (lat * 100).round() / 100;
    lon = (lon * 100).round() / 100;
    final start = chunk.first.time.toIso8601String().substring(0, 19);
    final end = chunk.last.time.toIso8601String().substring(0, 19);
    return Uri.parse(
      '$_baseHost'
      '?service=WMS&request=GetFeatureInfo'
      '&layers=precipitation_nowcast&query_layers=precipitation_nowcast'
      '&format=image%2Fpng&info_format=application%2Fjson'
      '&crs=EPSG%3A4326&width=1&height=1&x=0&y=0'
      '&bbox=${lon - delta},${lat - delta},${lon + delta},${lat + delta}'
      '&DATASET=radar_forecast_2.0'
      '&TIME=${start}Z/${end}Z',
    );
  }

  // ---------------------------------------------------------------------------
  // Layer config
  // ---------------------------------------------------------------------------

  @override
  RadarLayerConfig getLayerConfig(RadarFrame frame) {
    final (west, south, east, north) = KnmiRadarConstants.imageBounds;
    const mercator = SphericalMercator();
    return RadarLayerConfig.image(
      Uri.parse(
        '$_baseHost?DATASET=radar_forecast_2.0'
        '&SERVICE=WMS&REQUEST=GetMap&VERSION=1.3.0'
        '&LAYERS=precipitation_nowcast&STYLES='
        '&FORMAT=image/png&TRANSPARENT=true&CRS=EPSG:3857'
        '&WIDTH=${KnmiRadarConstants.imageWidth}'
        '&HEIGHT=${KnmiRadarConstants.imageHeight}'
        '&BBOX=${west.round()},${south.round()},${east.round()},${north.round()}'
        '&TIME=${frame.frameId}',
      ),
      imageBounds: LatLngBounds(
        mercator.unproject(Point(west, south)),
        mercator.unproject(Point(east, north)),
      ),
      headers: _authHeaders,
      apiClient: _client,
    );
  }
}
