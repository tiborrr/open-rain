import 'dart:async';
import 'dart:convert';
import 'dart:math' show Point;

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:http/http.dart' as http;

import '../constants/knmi_radar_constants.dart';
import '../domain/models/radar_frame.dart';
import '../domain/models/radar_layer_config.dart';
import '../providers/radar_provider.dart';
import '../utils/cache_store.dart';
import '../utils/knmi_api_client.dart';
import '../utils/radar_image.dart';
import '../utils/result.dart';

/// Rain radar provider for the United Kingdom and Ireland (including London),
/// backed by static EUMETNET OPERA (CC BY 4.0) paletted PNGs and optical-flow
/// nowcast frames published by Open Rain's Blood radar worker.
///
/// Images use KNMI's exact 6-colour palette in EPSG:3857 Web Mercator so
/// [RadarImage] and [RadarPalette] render them identically in light and dark
/// themes, with no API key required and no user coordinates sent.
class OperaRadarService extends RadarProvider {
  OperaRadarService({
    KnmiApiClient? apiClient,
    http.Client? httpClient,
    CacheStore? cacheStore,
    DateTime Function()? now,
  }) : _httpClient = httpClient ?? http.Client(),
       _apiClient = apiClient,
       _cache = cacheStore ?? CacheStore(),
       _now = now ?? (() => clock.now());

  static final Uri baseUri = Uri.parse(
    'https://open-rain.casteleijn.com/radar/uk/',
  );
  static final Uri framesUri = baseUri.resolve('frames.json');

  static const String _cacheKey = 'opera_uk_frames_v2';
  static const String frameIdPrefix = 'opera:';

  /// Default UK & Ireland Web Mercator bounds (metres, EPSG:3857), matching
  /// `radar-worker/proj.blood` until `frames.json` supplies live bounds.
  static const (double, double, double, double) defaultBoundsMeters = (
    -1224514,
    6274861,
    278299,
    8670316,
  );

  static final RegExp _validFilename = RegExp(r'^[A-Za-z0-9_+.-]+\.png$');

  final http.Client _httpClient;
  KnmiApiClient? _apiClient;
  final CacheStore _cache;
  final DateTime Function() _now;

  LatLngBounds _bounds = _boundsFromMeters(defaultBoundsMeters);

  /// Maps each stable time-based `frameId` to its current PNG filename so
  /// 5-minute forecast refreshes swap the image in place without remounting
  /// the map layer.
  final Map<String, String> _frameFiles = <String, String>{};

  KnmiApiClient get _imageClient =>
      _apiClient ??= KnmiApiClient(httpClient: _httpClient);

  /// Whether [frame] belongs to this provider.
  static bool handlesFrame(RadarFrame frame) =>
      frame.frameId.startsWith(frameIdPrefix);

  /// United Kingdom and Ireland where EUMETNET OPERA has live radar coverage
  /// (excludes Shetland above 59.5°N and far south-west Ireland west of
  /// 9.3°W south of 52.5°N where OPERA reports missing data).
  static bool coversUkAndIreland(double lat, double lon) =>
      lat >= 49.0 &&
      lat <= 59.5 &&
      lon >= -11.0 &&
      lon <= 2.5 &&
      !(lat < 52.5 && lon < -9.3);

  @override
  bool covers(double lat, double lon) => coversUkAndIreland(lat, lon);

  @override
  bool hasPointNowcast(double lat, double lon) => false;

  @override
  bool ownsFrame(RadarFrame frame, double lat, double lon) =>
      covers(lat, lon) && handlesFrame(frame);

  @override
  void invalidateCaches() => RadarImageCache.instance.refreshes++;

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
      var parsed = await _fetchManifest(forceRefresh: forceRefresh);
      if (parsed != null && _isOutdated(parsed.freshnessBase)) {
        await _cache.invalidate(_cacheKey);
        parsed = await _fetchManifest(forceRefresh: true);
        if (parsed != null && _isOutdated(parsed.freshnessBase)) {
          return const Result.ok([]);
        }
      }
      if (parsed == null) return const Result.ok([]);
      _bounds = parsed.bounds;
      _frameFiles.addAll(parsed.frameFiles);
      return Result.ok(parsed.frames);
    } on Exception catch (e) {
      debugPrint('OPERA radar: failed to fetch radar frames: $e');
      return Result.err(e);
    } catch (e) {
      debugPrint('OPERA radar: failed to fetch radar frames: $e');
      return Result.err(Exception(e.toString()));
    }
  }

  @override
  RadarLayerConfig getLayerConfig(RadarFrame frame) {
    final mapped = _frameFiles[frame.frameId];
    final file =
        mapped ??
        (frame.frameId.startsWith(frameIdPrefix)
            ? frame.frameId.substring(frameIdPrefix.length)
            : frame.frameId);
    return RadarLayerConfig.image(
      baseUri.resolve(file),
      imageBounds: _bounds,
      apiClient: _imageClient,
    );
  }

  @override
  void close() {
    if (_apiClient != null) {
      _apiClient!.close();
    } else {
      _httpClient.close();
    }
  }

  bool _isOutdated(DateTime freshnessBase) =>
      _now().toUtc().difference(freshnessBase) > RadarFreshness.maxAge;

  Future<
    ({
      LatLngBounds bounds,
      DateTime freshnessBase,
      List<RadarFrame> frames,
      Map<String, String> frameFiles,
    })?
  >
  _fetchManifest({required bool forceRefresh}) async {
    final raw = await _cache.getOrFetch(
      key: _cacheKey,
      forceRefresh: forceRefresh,
      expiresAt: CacheExpiration.alignedNext(
        KnmiRadarConstants.cacheExpirationIntervalMinutes,
        KnmiRadarConstants.cacheExpirationDelayMinutes,
      ),
      fetch: () async {
        final response = await _httpClient
            .get(framesUri, headers: const {'Accept': 'application/json'})
            .timeout(KnmiRadarConstants.requestTimeout);
        if (response.statusCode != 200) {
          throw Exception('OPERA radar HTTP ${response.statusCode}');
        }
        return json.decode(response.body) as Map<String, dynamic>;
      },
    );
    if (raw is! Map) return null;
    return _parseManifest(Map<String, dynamic>.from(raw));
  }

  static ({
    LatLngBounds bounds,
    DateTime freshnessBase,
    List<RadarFrame> frames,
    Map<String, String> frameFiles,
  })?
  _parseManifest(Map<String, dynamic> data) {
    final rawFrames = data['frames'];
    if (rawFrames is! List || rawFrames.isEmpty) return null;

    final bounds = _parseBounds(data['bounds']);
    final declaredLatest = _parseUtc(data['latestObserved']);

    final observed = <({DateTime time, String file})>[];
    final forecast = <({DateTime time, String file, DateTime baseTime})>[];

    for (final item in rawFrames) {
      if (item is! Map) continue;
      final time = _parseUtc(item['time']);
      final file = item['file'];
      final kind = item['kind'];
      if (time == null || file is! String) continue;
      if (!_isValidFilename(file)) continue;

      if (kind == 'forecast') {
        final baseTime = _parseUtc(item['baseTime']);
        if (baseTime == null) continue;
        forecast.add((time: time, file: file, baseTime: baseTime));
      } else {
        observed.add((time: time, file: file));
      }
    }

    if (observed.isEmpty && forecast.isEmpty) return null;
    observed.sort((a, b) => a.time.compareTo(b.time));
    forecast.sort((a, b) => a.time.compareTo(b.time));

    // Judge freshness from the frames themselves (newest observed frame or
    // forecast baseTime, whichever is later) so a stale manifest can never be
    // masked by a newer declared `latestObserved` field.
    DateTime? actualLatest;
    if (observed.isNotEmpty) {
      actualLatest = observed.last.time;
    }
    for (final entry in forecast) {
      if (actualLatest == null || entry.baseTime.isAfter(actualLatest)) {
        actualLatest = entry.baseTime;
      }
    }
    if (actualLatest == null) return null;
    final freshnessBase =
        declaredLatest != null && declaredLatest.isBefore(actualLatest)
        ? declaredLatest
        : actualLatest;

    // Align observed frames to the 10-minute map cadence anchored at
    // actualLatest so observed and +10m..+120m forecast steps stay evenly
    // spaced even when actualLatest falls on an :x5 minute.
    const stepMinutes = KnmiRadarConstants.mapFrameIntervalMinutes;
    final selectedObserved = forecast.isEmpty
        ? observed
        : [
            for (final entry in observed)
              if (actualLatest.difference(entry.time).inMinutes % stepMinutes ==
                  0)
                entry,
          ];

    final frameFiles = <String, String>{};
    final framesById = <String, RadarFrame>{};

    for (final entry in selectedObserved) {
      final id = _frameIdForTime(entry.time);
      frameFiles[id] = entry.file;
      framesById[id] = RadarFrame(
        frameId: id,
        time: entry.time,
        issuedAt: entry.time,
      );
    }
    for (final entry in forecast) {
      final id = _frameIdForTime(entry.time);
      // Do not overwrite an observed frame at the same timestamp.
      if (framesById.containsKey(id)) continue;
      frameFiles[id] = entry.file;
      framesById[id] = RadarFrame(
        frameId: id,
        time: entry.time,
        issuedAt: entry.baseTime,
      );
    }

    final frames = framesById.values.toList()
      ..sort((a, b) => a.time.compareTo(b.time));

    return (
      bounds: bounds,
      freshnessBase: freshnessBase,
      frames: frames,
      frameFiles: frameFiles,
    );
  }

  static String _frameIdForTime(DateTime time) =>
      '$frameIdPrefix${time.toIso8601String().split('.').first}Z';

  static bool _isValidFilename(String name) =>
      _validFilename.hasMatch(name) && !name.contains('..');

  static DateTime? _parseUtc(Object? raw) {
    if (raw is! String || raw.isEmpty) return null;
    return DateTime.tryParse(raw)?.toUtc();
  }

  static LatLngBounds _parseBounds(Object? raw) {
    if (raw is Map) {
      final w = raw['west'];
      final s = raw['south'];
      final e = raw['east'];
      final n = raw['north'];
      if (w is num && s is num && e is num && n is num) {
        final wd = w.toDouble();
        final sd = s.toDouble();
        final ed = e.toDouble();
        final nd = n.toDouble();
        if (wd.isFinite &&
            sd.isFinite &&
            ed.isFinite &&
            nd.isFinite &&
            wd < ed &&
            sd < nd) {
          return _boundsFromMeters((wd, sd, ed, nd));
        }
      }
    }
    return _boundsFromMeters(defaultBoundsMeters);
  }

  static LatLngBounds _boundsFromMeters(
    (double, double, double, double) meters,
  ) {
    final (west, south, east, north) = meters;
    const mercator = SphericalMercator();
    return LatLngBounds(
      mercator.unproject(Point(west, south)),
      mercator.unproject(Point(east, north)),
    );
  }
}
