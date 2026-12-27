import 'dart:async';
import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../domain/models/radar_frame.dart';
import '../domain/models/radar_layer_config.dart';
import '../providers/radar_provider.dart';
import '../utils/cache_store.dart';
import '../utils/radar_palette.dart';
import '../utils/result.dart';

/// Observed rain radar provider backed by the public RainViewer API.
///
/// Used for the United Kingdom and Ireland (including London), outside KNMI's
/// radar footprint. Provides the past 2 hours of observed composite radar
/// imagery in 10-minute steps, with no API key required.
class RainViewerService extends RadarProvider {
  RainViewerService({
    http.Client? httpClient,
    CacheStore? cacheStore,
    DateTime Function()? now,
  }) : _client = httpClient ?? http.Client(),
       _cache = cacheStore ?? CacheStore(),
       _now = now ?? (() => clock.now());

  static final Uri mapsUri = Uri.parse(
    'https://api.rainviewer.com/public/weather-maps.json',
  );

  static const String _defaultHost = 'https://tilecache.rainviewer.com';
  static const String _cacheKey = 'rainviewer_weather_maps_v1';
  static const String frameIdPrefix = 'rv:';

  /// RainViewer public API caps native radar tiles at zoom 7; higher zooms
  /// return a placeholder image unless `flutter_map` upscales from z7.
  static const int maxNativeZoom = 7;

  /// 256px Universal Blue (scheme 2) with smoothing and snow colours.
  static const String _tileSuffix = '/256/{z}/{x}/{y}/2/1_1.png';

  static const Duration _timeout = Duration(seconds: 15);
  static final RegExp _validPath = RegExp(r'^/v2/radar/[A-Za-z0-9_-]+$');

  final http.Client _client;
  final CacheStore _cache;
  final DateTime Function() _now;

  String _host = _defaultHost;

  /// Whether [frame] belongs to this provider.
  static bool handlesFrame(RadarFrame frame) =>
      frame.frameId.startsWith(frameIdPrefix);

  /// United Kingdom and Ireland, where UK Met Office and Met Éireann radars
  /// provide verified coverage in RainViewer's composite.
  static bool coversUkAndIreland(double lat, double lon) =>
      lat >= 49.8 && lat <= 60.9 && lon >= -10.6 && lon <= 1.8;

  @override
  bool covers(double lat, double lon) => coversUkAndIreland(lat, lon);

  @override
  bool hasPointNowcast(double lat, double lon) => false;

  @override
  bool ownsFrame(RadarFrame frame, double lat, double lon) =>
      covers(lat, lon) && handlesFrame(frame);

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
      var parsed = await _fetchMaps(forceRefresh: forceRefresh);
      if (parsed != null && _isOutdated(parsed.frames)) {
        await _cache.invalidate(_cacheKey);
        parsed = await _fetchMaps(forceRefresh: true);
        if (parsed != null && _isOutdated(parsed.frames)) {
          return const Result.ok([]);
        }
      }
      if (parsed == null) return const Result.ok([]);
      _host = parsed.host;
      return Result.ok(parsed.frames);
    } on Exception catch (e) {
      debugPrint('RainViewer: failed to fetch radar frames: $e');
      return Result.err(e);
    } catch (e) {
      debugPrint('RainViewer: failed to fetch radar frames: $e');
      return Result.err(Exception(e.toString()));
    }
  }

  @override
  RadarLayerConfig getLayerConfig(RadarFrame frame) {
    final path = frame.frameId.startsWith(frameIdPrefix)
        ? frame.frameId.substring(frameIdPrefix.length)
        : frame.frameId;
    return RadarLayerConfig.tiles(
      '$_host$path$_tileSuffix',
      maxNativeZoom: maxNativeZoom,
      httpClient: _client,
      legendPalette: RadarPalette.universalBlue,
    );
  }

  @override
  void close() => _client.close();

  bool _isOutdated(List<RadarFrame> frames) =>
      frames.isNotEmpty &&
      _now().toUtc().difference(frames.last.time) > RadarFreshness.maxAge;

  Future<({String host, List<RadarFrame> frames})?> _fetchMaps({
    required bool forceRefresh,
  }) async {
    final raw = await _cache.getOrFetch(
      key: _cacheKey,
      forceRefresh: forceRefresh,
      expiresAt: CacheExpiration.alignedNext(10, 1),
      fetch: () async {
        final response = await _client
            .get(mapsUri, headers: const {'Accept': 'application/json'})
            .timeout(_timeout);
        if (response.statusCode != 200) {
          throw Exception('RainViewer HTTP ${response.statusCode}');
        }
        return json.decode(response.body) as Map<String, dynamic>;
      },
    );
    if (raw is! Map) return null;
    return _parseMaps(Map<String, dynamic>.from(raw));
  }

  static ({String host, List<RadarFrame> frames})? _parseMaps(
    Map<String, dynamic> data,
  ) {
    final host = _validatedHost(data['host'] as String?) ?? _defaultHost;
    final radar = data['radar'];
    if (radar is! Map) return null;
    final past = radar['past'];
    if (past is! List || past.isEmpty) return null;

    final entries = <({DateTime time, String path})>[];
    for (final item in past) {
      if (item is! Map) continue;
      final seconds = item['time'];
      final path = item['path'];
      if (seconds is! num || path is! String) continue;
      if (!_validPath.hasMatch(path)) continue;
      entries.add((
        time: DateTime.fromMillisecondsSinceEpoch(
          seconds.toInt() * 1000,
          isUtc: true,
        ),
        path: path,
      ));
    }
    if (entries.isEmpty) return null;
    entries.sort((a, b) => a.time.compareTo(b.time));
    final newest = entries.last.time;
    return (
      host: host,
      frames: [
        for (final entry in entries)
          RadarFrame(
            frameId: '$frameIdPrefix${entry.path}',
            time: entry.time,
            issuedAt: newest,
          ),
      ],
    );
  }

  static String? _validatedHost(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    final uri = Uri.tryParse(raw.trim());
    if (uri == null || uri.scheme != 'https') return null;
    final host = uri.host.toLowerCase();
    if (host != 'rainviewer.com' && !host.endsWith('.rainviewer.com')) {
      return null;
    }
    return '${uri.scheme}://${uri.authority}';
  }
}
