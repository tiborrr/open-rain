import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../domain/models/knmi_warning.dart';
import '../providers/warnings_provider.dart';
import '../utils/cache_store.dart';
import 'knmi_warnings_parser.dart';

/// Fetches official weather warnings (KNMI in the Netherlands, Met Office and
/// Environment Agency in the United Kingdom) via the public EUMETNET
/// MeteoAlarm CAP v1.2 Atom feeds.
///
/// Each country feed is stored in one cache entry, so coordinates are never
/// sent to MeteoAlarm and switching cities within a country requires no extra
/// network requests.
class KnmiWarningsService implements WeatherWarningsProvider {
  KnmiWarningsService({
    http.Client? httpClient,
    CacheStore? cacheStore,
    bool? isWeb,
  }) : _client = httpClient ?? http.Client(),
       _cache = cacheStore ?? CacheStore(),
       _isWeb = isWeb ?? kIsWeb;

  /// Official public MeteoAlarm Atom index for KNMI CAP alerts.
  static final Uri feedUri = Uri.parse(
    'https://feeds.meteoalarm.org/feeds/meteoalarm-legacy-atom-netherlands',
  );

  /// Official public MeteoAlarm Atom index for UK Met Office / Environment
  /// Agency CAP alerts.
  static final Uri ukFeedUri = Uri.parse(
    'https://feeds.meteoalarm.org/feeds/meteoalarm-legacy-atom-united-kingdom',
  );

  static const Duration _timeout = Duration(seconds: 15);

  /// Cached warning snapshots older than this are dropped in case a warning
  /// was cancelled while offline.
  static const Duration _maxSnapshotAge = Duration(hours: 2);

  /// Safety cap on individual CAP alert fetches per refresh.
  static const int _maxAlertsToFetch = 30;

  static final List<_WarningRegion> _regions = [
    _WarningRegion(
      feedUri: feedUri,
      cacheKey: 'knmi_warnings_nl_v1',
      defaultIssuer: 'KNMI',
      allowedWebHosts: const {'knmi.nl'},
      covers: coversNetherlands,
    ),
    _WarningRegion(
      feedUri: ukFeedUri,
      cacheKey: 'warnings_uk_v1',
      defaultIssuer: 'Met Office',
      allowedWebHosts: const {'metoffice.gov.uk', 'gov.uk'},
      covers: coversUnitedKingdom,
    ),
  ];

  final http.Client _client;
  final CacheStore _cache;
  final bool _isWeb;

  /// Coarse bounding box for the Netherlands and its KNMI coastal warning
  /// zones, avoiding unnecessary requests for locations far outside NL.
  static bool coversNetherlands(double lat, double lon) =>
      lat >= 50.7 && lat <= 53.7 && lon >= 2.2 && lon <= 7.3;

  /// Coarse bounding box for the United Kingdom (Great Britain and Northern
  /// Ireland, including London), disjoint from [coversNetherlands].
  static bool coversUnitedKingdom(double lat, double lon) =>
      lat >= 49.8 && lat <= 60.9 && lon >= -8.7 && lon <= 1.8;

  static _WarningRegion? _regionFor(double lat, double lon) {
    for (final region in _regions) {
      if (region.covers(lat, lon)) return region;
    }
    return null;
  }

  void close() => _client.close();

  @override
  Future<List<KnmiWarning>> lastWarnings({
    required double lat,
    required double lon,
  }) async {
    final region = _isWeb ? null : _regionFor(lat, lon);
    if (region == null) return const [];
    try {
      final cached = await _cache.readStaleDated(region.cacheKey);
      if (cached == null) return const [];
      return _matchSnapshot(cached, lat: lat, lon: lon);
    } catch (e) {
      debugPrint('KnmiWarningsService: could not read cached warnings: $e');
      return const [];
    }
  }

  @override
  Future<List<KnmiWarning>> fetchWarnings({
    required double lat,
    required double lon,
    bool forceRefresh = false,
  }) async {
    final region = _isWeb ? null : _regionFor(lat, lon);
    if (region == null) return const [];
    try {
      final previous = await _cache.readStaleDated(region.cacheKey);
      var hadPartialFailure = false;
      final cached = await _cache.getOrFetchDated(
        key: region.cacheKey,
        forceRefresh: forceRefresh,
        expiresAt: CacheExpiration.alignedNext(10, 1),
        fetch: () async {
          final result = await _fetchAllAlerts(
            region,
            _indexCachedEntries(previous),
          );
          hadPartialFailure = result.hadFailure;
          return result.entries;
        },
      );
      // Retry missing alerts on the next load instead of waiting 10 minutes.
      if (hadPartialFailure) {
        await _cache.write(region.cacheKey, cached.data, clock.now());
      }
      return _matchSnapshot(cached, lat: lat, lon: lon);
    } catch (e) {
      debugPrint('KnmiWarningsService: failed to load warnings: $e');
      return const [];
    }
  }

  Future<({List<Map<String, dynamic>> entries, bool hadFailure})>
  _fetchAllAlerts(
    _WarningRegion region,
    Map<String, Map<String, dynamic>> previousByUrl,
  ) async {
    final nowUtc = clock.now().toUtc();
    final feedResponse = await _client.get(region.feedUri).timeout(_timeout);
    if (feedResponse.statusCode != 200) {
      throw Exception('MeteoAlarm feed HTTP ${feedResponse.statusCode}');
    }
    final allCapUris = KnmiWarningsParser.parseAtomFeed(
      feedResponse.body,
      nowUtc: nowUtc,
    );
    if (allCapUris.length > _maxAlertsToFetch) {
      debugPrint(
        'KnmiWarningsService: truncating ${allCapUris.length} alerts to '
        '$_maxAlertsToFetch (highest severity kept)',
      );
    }
    final capUris = allCapUris.take(_maxAlertsToFetch).toList();
    if (capUris.isEmpty) {
      return (entries: const <Map<String, dynamic>>[], hadFailure: false);
    }

    final outcomes = await Future.wait([
      for (final uri in capUris) _fetchSingleAlert(uri, region),
    ]);

    var hadSuccess = false;
    var hadFailure = false;
    final entries = <Map<String, dynamic>>[];

    for (var i = 0; i < capUris.length; i++) {
      final url = capUris[i].toString();
      switch (outcomes[i]) {
        case _CapLoaded(:final alert):
          hadSuccess = true;
          entries.add({
            'url': url,
            'fetchedAt': nowUtc.toIso8601String(),
            'alert': alert.toJson(),
          });
        case _CapGone():
          hadSuccess = true;
        case _CapFailed():
          hadFailure = true;
          final prior = previousByUrl[url];
          if (prior != null && _isEntryFresh(prior, nowUtc)) {
            entries.add(prior);
          }
      }
    }

    if (!hadSuccess) {
      throw Exception('All ${capUris.length} MeteoAlarm CAP downloads failed');
    }
    return (entries: entries, hadFailure: hadFailure);
  }

  /// Fetches and parses one CAP alert without aborting sibling downloads.
  Future<_CapOutcome> _fetchSingleAlert(Uri uri, _WarningRegion region) async {
    try {
      final response = await _client.get(uri).timeout(_timeout);
      if (response.statusCode == 404 || response.statusCode == 410) {
        return const _CapGone();
      }
      if (response.statusCode != 200) {
        debugPrint(
          'KnmiWarningsService: CAP HTTP ${response.statusCode} for $uri',
        );
        return const _CapFailed();
      }
      try {
        final alert = KnmiWarningsParser.parseCapAlert(
          response.body,
          allowedWebHosts: region.allowedWebHosts,
          defaultIssuer: region.defaultIssuer,
        );
        return alert == null ? const _CapGone() : _CapLoaded(alert);
      } catch (e) {
        debugPrint('KnmiWarningsService: failed to parse CAP $uri: $e');
        return const _CapGone();
      }
    } catch (e) {
      debugPrint('KnmiWarningsService: failed to fetch CAP $uri: $e');
      return const _CapFailed();
    }
  }

  static Map<String, Map<String, dynamic>> _indexCachedEntries(
    CachedValue? snapshot,
  ) {
    final raw = snapshot?.data;
    if (raw is! List) return const {};
    final map = <String, Map<String, dynamic>>{};
    for (final entry in raw) {
      if (entry is! Map) continue;
      final typed = Map<String, dynamic>.from(entry);
      final url = typed['url'] as String?;
      if (url != null && url.isNotEmpty) {
        map[url] = typed;
      }
    }
    return map;
  }

  static bool _isEntryFresh(Map<String, dynamic> entry, DateTime nowUtc) {
    final fetchedAt = DateTime.tryParse(entry['fetchedAt'] as String? ?? '')
        ?.toUtc();
    return fetchedAt != null &&
        nowUtc.difference(fetchedAt) <= _maxSnapshotAge;
  }

  List<KnmiWarning> _matchSnapshot(
    CachedValue snapshot, {
    required double lat,
    required double lon,
  }) {
    final nowUtc = clock.now().toUtc();
    if (nowUtc.difference(snapshot.savedAt.toUtc()) > _maxSnapshotAge) {
      return const [];
    }
    final raw = snapshot.data;
    if (raw is! List) return const [];

    final byId = <String, KnmiWarning>{};
    for (final entry in raw) {
      if (entry is! Map) continue;
      final typed = Map<String, dynamic>.from(entry);
      final Map<String, dynamic> alertJson;
      if (typed['alert'] is Map) {
        if (!_isEntryFresh(typed, nowUtc)) continue;
        alertJson = Map<String, dynamic>.from(typed['alert'] as Map);
      } else {
        alertJson = typed;
      }
      final cap = KnmiCapAlert.tryFromJson(alertJson);
      final matched = cap?.matchLocation(lat, lon, nowUtc: nowUtc);
      if (matched != null) {
        byId[matched.id] = matched;
      }
    }

    final warnings = byId.values.toList()
      ..sort((a, b) {
        final byLevel = b.level.rank.compareTo(a.level.rank);
        if (byLevel != 0) return byLevel;
        final aActive = a.isActiveAt(nowUtc);
        final bActive = b.isActiveAt(nowUtc);
        if (aActive != bActive) return aActive ? -1 : 1;
        final byOnset = a.onset.compareTo(b.onset);
        if (byOnset != 0) return byOnset;
        return a.id.compareTo(b.id);
      });
    return warnings;
  }
}

class _WarningRegion {
  const _WarningRegion({
    required this.feedUri,
    required this.cacheKey,
    required this.defaultIssuer,
    required this.allowedWebHosts,
    required this.covers,
  });

  final Uri feedUri;
  final String cacheKey;
  final String defaultIssuer;
  final Set<String> allowedWebHosts;
  final bool Function(double lat, double lon) covers;
}

sealed class _CapOutcome {
  const _CapOutcome();
}

final class _CapLoaded extends _CapOutcome {
  const _CapLoaded(this.alert);
  final KnmiCapAlert alert;
}

final class _CapGone extends _CapOutcome {
  const _CapGone();
}

final class _CapFailed extends _CapOutcome {
  const _CapFailed();
}
