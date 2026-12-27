import 'dart:math' show Point;

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../constants/knmi_radar_constants.dart';
import '../domain/models/radar_frame.dart';
import '../domain/models/radar_layer_config.dart';
import '../domain/models/weather_models.dart';
import '../providers/radar_provider.dart';
import '../utils/cache_store.dart';
import '../utils/knmi_api_client.dart';
import '../utils/radar_image.dart';
import '../utils/result.dart';
import 'knmi_capabilities.dart';
import 'knmi_gfi.dart';
import 'opera_radar_service.dart';

/// KNMI WMS radar provider.
///
/// Responsibilities split out so this file stays small:
/// * HTTP/quota: [KnmiApiClient]
/// * JSON+expiry caching: [CacheStore]
/// * `GetCapabilities` XML parsing: [KnmiCapabilities]
/// * `GetFeatureInfo` JSON parsing: [KnmiGfi]
///
/// What lives here: dataset URL composition and the fallback frame timeline. Returns [Result] from every async path so
/// callers cannot drop exceptions silently.
class KNMIService extends RadarProvider {
  KNMIService({
    String? wmsApiKey,
    KnmiApiClient? apiClient,
    CacheStore? cacheStore,
    DateTime Function()? now,
  }) : _wmsApiKey = _sanitizeKey(wmsApiKey),
       _client = apiClient ?? KnmiApiClient(),
       _cache = cacheStore ?? CacheStore(),
       _now = now ?? (() => clock.now());

  static const String _authenticatedHost =
      'https://api.dataplatform.knmi.nl/wms/adaguc-server';
  static const String _anonymousHost =
      'https://anonymous.api.dataplatform.knmi.nl/wms/adaguc-server';

  String? _wmsApiKey;
  String? get wmsApiKey => _wmsApiKey;
  final KnmiApiClient _client;
  final CacheStore _cache;

  /// The current time; only tests set it.
  final DateTime Function() _now;

  String get _baseHost =>
      _wmsApiKey != null ? _authenticatedHost : _anonymousHost;

  Map<String, String>? get _authHeaders =>
      _wmsApiKey != null ? {'Authorization': _wmsApiKey!} : null;

  /// Update the active API key at runtime.
  ///
  /// `null` or empty value switches back to the anonymous endpoint.
  @override
  void setApiKey(String? key) {
    _wmsApiKey = _sanitizeKey(key);
    _client.resetFallback();
  }

  /// Also true when KNMI cannot be reached to tell.
  @override
  Future<bool> acceptsKey(String key) => _client.acceptsKey(
    Uri.parse('$_authenticatedHost$_capabilitiesQuery'),
    key.trim(),
  );

  static const String _capabilitiesQuery =
      '?SERVICE=WMS&REQUEST=GetCapabilities&DATASET=radar_forecast_2.0';

  @override
  void invalidateCaches() => RadarImageCache.instance.refreshes++;

  @override
  bool covers(double lat, double lon) => KnmiRadarConstants.covers(lat, lon);

  @override
  bool hasPointNowcast(double lat, double lon) =>
      KnmiRadarConstants.covers(lat, lon);

  @override
  bool ownsFrame(RadarFrame frame, double lat, double lon) =>
      covers(lat, lon) && !OperaRadarService.handlesFrame(frame);

  /// Closes the underlying HTTP client.
  @override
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
    double? lat,
    double? lon,
    bool forceRefresh = false,
  }) async {
    if (lat != null && lon != null && !covers(lat, lon)) {
      return const Result.ok([]);
    }
    try {
      var times = await _discoverAvailableTimes(forceRefresh: forceRefresh);
      if (_isOutdated(times)) {
        // The saved list can be old. Ask once more.
        await _cache.invalidate(_capabilitiesCacheKey);
        times = await _discoverAvailableTimes(forceRefresh: true);
        // KNMI answers, but has made no new nowcast for a while.
        if (_isOutdated(times)) return const Result.ok([]);
      }
      if (times.isNotEmpty) {
        return Result.ok(_frames(times, issuedAt: _nowcastOf(times)));
      }
    } catch (e) {
      debugPrint('KNMI WMS: capabilities discovery failed: $e');
    }

    return Result.ok(_fallbackFrames());
  }

  /// The measurement behind [times], which run until the end of its nowcast.
  static DateTime _nowcastOf(List<DateTime> times) =>
      times.last.subtract(KnmiRadarConstants.nowcastLength);

  bool _isOutdated(List<DateTime> times) =>
      times.isNotEmpty &&
      _now().difference(_nowcastOf(times)) > RadarFreshness.maxAge;

  List<RadarFrame> _fallbackFrames() {
    final stepMinutes = KnmiRadarConstants.fallbackFrameStep.inMinutes;
    final now = _now().toUtc();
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
    ], issuedAt: _newestNowcast(now));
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

  /// The coming hour from the newest nowcast. For the rain alerts.
  static List<RadarFrame> nextHour(DateTime nowUtc) {
    final nowcast = _newestNowcast(nowUtc);
    return _frames([
      for (var i = 0; i < _hourFrames; i++)
        nowcast.add(KnmiRadarConstants.fallbackFrameStep * i),
    ], issuedAt: nowcast);
  }

  static const int _hourFrames = 14;

  /// The nowcast that must be out by now: KNMI makes one every 5 minutes and
  /// needs a few minutes for it.
  static DateTime _newestNowcast(DateTime nowUtc) {
    const step = KnmiRadarConstants.defaultFrameIntervalMinutes;
    final time = nowUtc.subtract(const Duration(minutes: step));
    return DateTime.utc(
      time.year,
      time.month,
      time.day,
      time.hour,
      time.minute ~/ step * step,
    );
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
              nowUtc: _now().toUtc(),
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
    bool forceRefresh = false,
  }) async {
    if (frames.isEmpty) return const Result.ok(null);
    // Outside the radar's reach "no rain" would mean "not measured".
    if (!KnmiRadarConstants.covers(lat, lon)) return const Result.ok(null);

    try {
      final key = _seriesKey(
        lat,
        lon,
        // Only the coming hour, for the alerts: too short for the chart.
        isHour: frames.length <= _hourFrames,
      );
      var isHalf = false;
      final cached = await _cache.getOrFetchDated(
        key: key,
        forceRefresh: forceRefresh,
        expiresAt: CacheExpiration.alignedNext(
          KnmiRadarConstants.cacheExpirationIntervalMinutes,
          KnmiRadarConstants.cacheExpirationDelayMinutes,
        ),
        fetch: () async {
          final parts = await _fetchGfiParts(
            lat: lat,
            lon: lon,
            frames: frames,
          );
          isHalf = parts.contains(null);
          return [for (final part in parts) ...?part];
        },
      );
      // Good enough for now, but ask for the other half at the next load.
      if (isHalf) await _cache.write(key, cached.data, _now());
      final series = _parseSeries(cached);
      // After a failed request this is the last series, which gets outdated. So
      // does the newest one when KNMI stops making them.
      final isOld =
          series != null &&
          _now().difference(series.issuedAt!) > RadarFreshness.maxAge;
      return Result.ok(isOld ? null : series);
    } on Exception catch (e) {
      return Result.err(e);
    } catch (e) {
      return Result.err(Exception(e.toString()));
    }
  }

  @override
  Future<MinutelyForecast?> lastPrecipitationSeries({
    required double lat,
    required double lon,
  }) async {
    final cached = await _cache.readStaleDated(
      _seriesKey(lat, lon, isHour: false),
    );
    return cached == null ? null : _parseSeries(cached);
  }

  /// One entry per place: with the frame times in the key, every new set of
  /// frames would leave an old entry behind.
  static String _seriesKey(double lat, double lon, {required bool isHour}) =>
      'knmi_precip_${lat.toStringAsFixed(4)}_${lon.toStringAsFixed(4)}'
      '${isHour ? '_hour' : ''}';

  static MinutelyForecast? _parseSeries(CachedValue cached) {
    final series = KnmiGfi.parseSeries(cached.data);
    return series == null
        ? null
        : MinutelyForecast(
            times: series.times,
            precipitation: series.precipitation,
            isRadar: true,
            // The first step is the measurement itself.
            issuedAt: series.times.first,
          );
  }

  /// Both halves of the series. One may be `null`: the other still covers the
  /// whole time span, in steps of 10 minutes. Throws when both failed, so the
  /// cache keeps the last series.
  Future<List<List<dynamic>?>> _fetchGfiParts({
    required double lat,
    required double lon,
    required List<RadarFrame> frames,
  }) async {
    final nowcast = frames.last.issuedAt;
    final times = [
      for (final f in frames)
        if (!f.time.isBefore(nowcast)) f.time,
    ];
    final answers = await Future.wait([
      for (final first in [0, 1])
        _fetchGfi(
          _buildGfiUri(
            lat: lat,
            lon: lon,
            nowcast: nowcast,
            times: [for (var i = first; i < times.length; i += 2) times[i]],
          ),
        ),
    ]);
    final parts = [
      for (final a in answers) a is List<dynamic> && a.isNotEmpty ? a : null,
    ];
    if (parts.every((p) => p == null)) {
      throw Exception('KNMI gave no rain series');
    }
    return parts;
  }

  Future<dynamic> _fetchGfi(Uri uri) async {
    final headers = <String, String>{
      'Accept': 'application/json',
      // ignore: use_null_aware_elements -- map-value null guard, not a key.
      if (_wmsApiKey != null) 'Authorization': _wmsApiKey!,
    };
    var result = await _client.get(uri, headers: headers);
    if (result is KnmiError) result = await _client.get(uri, headers: headers);
    switch (result) {
      case KnmiSuccess(:final response):
        return KnmiGfi.decodeBody(response);
      case KnmiQuotaExceeded():
        return null;
      case KnmiError(:final statusCode, :final body):
        debugPrint('KNMI WMS GFI Error: $statusCode $body');
        return null;
    }
  }

  /// Asks for the pixel of the map's image that holds the place, so the chart
  /// and the map agree. A pixel is about 1 km, which is all KNMI gets to know.
  ///
  /// [times] must skip every other step of KNMI's. For steps in a row, as a
  /// list or as a range (`from/to`), only the first value KNMI returns is
  /// right; the others are 0, which reads as dry, or memory garbage (seen in
  /// December 2026).
  Uri _buildGfiUri({
    required double lat,
    required double lon,
    required DateTime nowcast,
    required List<DateTime> times,
  }) {
    final (west, south, east, north) = KnmiRadarConstants.imageBounds;
    final point = const SphericalMercator().project(LatLng(lat, lon));
    final column =
        (point.dx - west) / (east - west) * KnmiRadarConstants.imageWidth;
    final row =
        (north - point.dy) / (north - south) * KnmiRadarConstants.imageHeight;
    return Uri.parse(
      '$_wmsQuery&REQUEST=GetFeatureInfo'
      '&QUERY_LAYERS=precipitation_nowcast&INFO_FORMAT=application/json'
      '&I=${column.floor().clamp(0, KnmiRadarConstants.imageWidth - 1)}'
      '&J=${row.floor().clamp(0, KnmiRadarConstants.imageHeight - 1)}'
      '&TIME=${times.map(_formatTime).join(',')}'
      '&DIM_reference_time=${_formatTime(nowcast)}',
    );
  }

  /// The radar layer on the grid of the map's images.
  String get _wmsQuery {
    final (west, south, east, north) = KnmiRadarConstants.imageBounds;
    return '$_baseHost?DATASET=radar_forecast_2.0'
        '&SERVICE=WMS&VERSION=1.3.0&LAYERS=precipitation_nowcast'
        '&CRS=EPSG:3857'
        '&WIDTH=${KnmiRadarConstants.imageWidth}'
        '&HEIGHT=${KnmiRadarConstants.imageHeight}'
        '&BBOX=${west.round()},${south.round()},${east.round()},${north.round()}';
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
        '$_wmsQuery&REQUEST=GetMap&STYLES='
        '&FORMAT=image/png&TRANSPARENT=true&TIME=${frame.frameId}',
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
