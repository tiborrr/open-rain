import 'dart:math' as math;

import 'package:xml/xml.dart';

import '../domain/models/knmi_warning.dart';

/// A geographic area in a CAP `<info>` block, defined by one or more polygons.
class KnmiCapArea {
  const KnmiCapArea({required this.polygons, this.areaDesc});

  final String? areaDesc;

  /// Polygon rings in `(lat, lon)` WGS 84 order.
  final List<List<(double, double)>> polygons;

  bool contains(double lat, double lon) => polygons.any(
    (ring) => KnmiWarningsParser.pointInPolygon(lat, lon, ring),
  );

  Map<String, dynamic> toJson() => {
    if (areaDesc != null) 'areaDesc': areaDesc,
    'polygons': [
      for (final ring in polygons)
        [
          for (final (lat, lon) in ring) [lat, lon],
        ],
    ],
  };

  factory KnmiCapArea.fromJson(Map<String, dynamic> json) {
    final rawPolygons = json['polygons'] as List? ?? const [];
    return KnmiCapArea(
      areaDesc: json['areaDesc'] as String?,
      polygons: [
        for (final ring in rawPolygons)
          if (ring is List)
            [
              for (final point in ring)
                if (point is List && point.length >= 2)
                  ((point[0] as num).toDouble(), (point[1] as num).toDouble()),
            ],
      ],
    );
  }
}

/// One language-specific `<info>` block inside a CAP alert.
class KnmiCapInfo {
  const KnmiCapInfo({
    required this.language,
    required this.level,
    required this.phenomenon,
    required this.onset,
    required this.expires,
    required this.event,
    required this.headline,
    required this.description,
    required this.areas,
    this.hasExplicitEnd = true,
    this.instruction,
    this.webUrl,
    this.issuer,
  });

  final String language;
  final KnmiWarningLevel level;
  final KnmiWarningPhenomenon phenomenon;
  final DateTime onset;
  final DateTime expires;
  final bool hasExplicitEnd;
  final String event;
  final String headline;
  final String description;
  final String? instruction;
  final String? webUrl;
  final String? issuer;
  final List<KnmiCapArea> areas;

  Map<String, dynamic> toJson() => {
    'language': language,
    'level': level.name,
    'phenomenon': phenomenon.name,
    'onset': onset.toUtc().toIso8601String(),
    'expires': expires.toUtc().toIso8601String(),
    if (!hasExplicitEnd) 'hasExplicitEnd': false,
    'event': event,
    'headline': headline,
    'description': description,
    if (instruction != null) 'instruction': instruction,
    if (webUrl != null) 'webUrl': webUrl,
    if (issuer != null) 'issuer': issuer,
    'areas': [for (final a in areas) a.toJson()],
  };

  static KnmiCapInfo? tryFromJson(Map<String, dynamic> json) {
    final level = KnmiWarningLevel.tryParseName(json['level'] as String?);
    final onset = DateTime.tryParse(json['onset'] as String? ?? '')?.toUtc();
    final expires = DateTime.tryParse(json['expires'] as String? ?? '')?.toUtc();
    if (level == null || onset == null || expires == null) return null;
    final rawAreas = json['areas'] as List? ?? const [];
    return KnmiCapInfo(
      language: json['language'] as String? ?? 'en',
      level: level,
      phenomenon: KnmiWarningPhenomenon.fromName(json['phenomenon'] as String?),
      onset: onset,
      expires: expires,
      hasExplicitEnd: json['hasExplicitEnd'] as bool? ?? true,
      event: json['event'] as String? ?? '',
      headline: json['headline'] as String? ?? '',
      description: json['description'] as String? ?? '',
      instruction: json['instruction'] as String?,
      webUrl: json['webUrl'] as String?,
      issuer: json['issuer'] as String?,
      areas: [
        for (final area in rawAreas)
          if (area is Map)
            KnmiCapArea.fromJson(Map<String, dynamic>.from(area)),
      ],
    );
  }
}

/// A parsed KNMI CAP v1.2 alert covering one or more Dutch regions.
class KnmiCapAlert {
  const KnmiCapAlert({required this.id, required this.infos});

  final String id;
  final List<KnmiCapInfo> infos;

  /// Returns a [KnmiWarning] if this alert is unexpired at [nowUtc] and covers
  /// ([lat], [lon]), or `null` otherwise.
  KnmiWarning? matchLocation(
    double lat,
    double lon, {
    required DateTime nowUtc,
  }) {
    final texts = <String, KnmiWarningText>{};
    KnmiWarningLevel? highestLevel;
    KnmiWarningPhenomenon? phenomenon;
    DateTime? onset;
    DateTime? expires;
    var hasExplicitEnd = true;
    String? webUrl;
    String? issuer;

    for (final info in infos) {
      if (!info.expires.isAfter(nowUtc)) continue;
      KnmiCapArea? matchedArea;
      for (final area in info.areas) {
        if (area.contains(lat, lon)) {
          matchedArea = area;
          break;
        }
      }
      if (matchedArea == null) continue;

      if (highestLevel == null || info.level.rank > highestLevel.rank) {
        highestLevel = info.level;
        phenomenon = info.phenomenon;
      }
      if (onset == null || info.onset.isBefore(onset)) {
        onset = info.onset;
      }
      if (expires == null || info.expires.isAfter(expires)) {
        expires = info.expires;
      }
      if (!info.hasExplicitEnd) hasExplicitEnd = false;
      webUrl ??= info.webUrl;
      issuer ??= info.issuer;
      texts.putIfAbsent(
        info.language,
        () => KnmiWarningText(
          event: info.event,
          headline: info.headline,
          description: info.description,
          instruction: info.instruction,
          areaName: matchedArea?.areaDesc,
        ),
      );
    }

    if (highestLevel == null ||
        phenomenon == null ||
        onset == null ||
        expires == null ||
        texts.isEmpty) {
      return null;
    }

    return KnmiWarning(
      id: id,
      level: highestLevel,
      phenomenon: phenomenon,
      onset: onset,
      expires: expires,
      hasExplicitEnd: hasExplicitEnd,
      texts: texts,
      webUrl: webUrl,
      issuer: issuer,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'infos': [for (final info in infos) info.toJson()],
  };

  static KnmiCapAlert? tryFromJson(Map<String, dynamic> json) {
    final id = json['id'] as String?;
    final rawInfos = json['infos'] as List?;
    if (id == null || id.isEmpty || rawInfos == null) return null;
    final infos = [
      for (final raw in rawInfos)
        if (raw is Map)
          ?KnmiCapInfo.tryFromJson(Map<String, dynamic>.from(raw)),
    ];
    if (infos.isEmpty) return null;
    return KnmiCapAlert(id: id, infos: infos);
  }
}

/// Pure XML parser and polygon matcher for KNMI CAP alerts distributed via
/// EUMETNET MeteoAlarm.
abstract final class KnmiWarningsParser {
  KnmiWarningsParser._();

  static const _allowedCapHost = 'feeds.meteoalarm.org';

  /// Placeholder instructions KNMI writes when a warning has no advice.
  static const _emptyInstructions = {
    'no instructions available',
    'geen instructies beschikbaar',
  };

  /// Extracts deduplicated CAP XML URLs for active, public, non-minor alerts
  /// from the MeteoAlarm Netherlands Atom feed, sorted by severity descending
  /// (`extreme`, `severe`, `moderate`) so a fetch cap never drops the highest
  /// severity warnings.
  static List<Uri> parseAtomFeed(String xml, {required DateTime nowUtc}) {
    final document = XmlDocument.parse(xml);
    final byUrl = <String, ({Uri uri, int rank, int order})>{};
    var order = 0;

    for (final entry in _descendantsByLocalName(document.rootElement, 'entry')) {
      final status = _childText(entry, 'status')?.toLowerCase();
      if (status != null && status != 'actual') continue;

      final msgType = _childText(entry, 'message_type')?.toLowerCase();
      if (msgType == 'cancel' || msgType == 'ack' || msgType == 'error') {
        continue;
      }

      final severity = _childText(entry, 'severity')?.toLowerCase();
      if (severity == 'minor' || severity == 'unknown') continue;
      final rank = switch (severity) {
        'extreme' => 4,
        'severe' => 3,
        'moderate' => 2,
        _ => 1,
      };

      final expiresRaw = _childText(entry, 'expires');
      if (expiresRaw != null) {
        final expires = DateTime.tryParse(expiresRaw)?.toUtc();
        if (expires != null && !expires.isAfter(nowUtc)) continue;
      }

      for (final link in _childrenByLocalName(entry, 'link')) {
        if (link.getAttribute('type') != 'application/cap+xml') continue;
        final href = link.getAttribute('href')?.trim();
        if (href == null || href.isEmpty) continue;
        final uri = Uri.tryParse(href);
        if (uri == null ||
            uri.scheme != 'https' ||
            uri.host != _allowedCapHost) {
          continue;
        }
        final key = uri.toString();
        final existing = byUrl[key];
        if (existing == null || rank > existing.rank) {
          byUrl[key] = (
            uri: uri,
            rank: rank,
            order: existing?.order ?? order++,
          );
        }
      }
    }

    final sorted = byUrl.values.toList()
      ..sort((a, b) {
        final byRank = b.rank.compareTo(a.rank);
        return byRank != 0 ? byRank : a.order.compareTo(b.order);
      });
    return [for (final item in sorted) item.uri];
  }

  /// Parses one OASIS CAP v1.2 `<alert>` XML document issued via MeteoAlarm.
  ///
  /// Returns `null` when the alert is not an active public warning (for example
  /// tests, cancellations, or green/minor notices) or has no valid polygons.
  static KnmiCapAlert? parseCapAlert(
    String xml, {
    Set<String> allowedWebHosts = const {'knmi.nl'},
    String? defaultIssuer,
  }) {
    final document = XmlDocument.parse(xml);
    final root = document.rootElement;
    if (root.localName != 'alert') return null;

    final status = _childText(root, 'status')?.toLowerCase();
    if (status != 'actual') return null;

    final msgType = _childText(root, 'msgType')?.toLowerCase();
    if (msgType != 'alert' && msgType != 'update') return null;

    final scope = _childText(root, 'scope')?.toLowerCase();
    if (scope != null && scope.isNotEmpty && scope != 'public') return null;

    final id = _childText(root, 'identifier');
    if (id == null || id.isEmpty) return null;

    final sent = _parseDate(_childText(root, 'sent'));
    final infos = <KnmiCapInfo>[];

    for (final infoEl in _childrenByLocalName(root, 'info')) {
      final params = _parameters(infoEl);
      final awarenessLevel = params['awareness_level']?.trim();
      // Only fall back to <severity> when awareness_level is absent; an explicit
      // green all-clear ("1; green; Minor") may still carry <severity>Moderate.
      final level = awarenessLevel != null && awarenessLevel.isNotEmpty
          ? KnmiWarningLevel.tryParseAwarenessLevel(awarenessLevel)
          : KnmiWarningLevel.tryParseSeverity(_childText(infoEl, 'severity'));
      if (level == null) continue;

      final expires = _parseDate(_childText(infoEl, 'expires'));
      if (expires == null) continue;

      final onset =
          _parseDate(_childText(infoEl, 'onset')) ??
          _parseDate(_childText(infoEl, 'effective')) ??
          sent ??
          expires;

      // Open-ended KNMI alerts set <expires> to rolling sent + 24h (- 1s); that
      // is when the message lapses, not an announced end time of the hazard.
      final hasExplicitEnd =
          sent == null ||
          (expires.difference(sent) - const Duration(hours: 24)).abs() >
              const Duration(minutes: 1);

      final areas = <KnmiCapArea>[];
      for (final areaEl in _childrenByLocalName(infoEl, 'area')) {
        final polygons = <List<(double, double)>>[
          for (final polyEl in _childrenByLocalName(areaEl, 'polygon'))
            if (_parsePolygon(polyEl.innerText) case final ring
                when ring.length >= 3)
              ring,
        ];
        if (polygons.isEmpty) continue;
        areas.add(
          KnmiCapArea(
            areaDesc: _childText(areaEl, 'areaDesc'),
            polygons: polygons,
          ),
        );
      }
      if (areas.isEmpty) continue;

      final langRaw = _childText(infoEl, 'language') ?? 'en';
      final language = langRaw.toLowerCase().split(RegExp(r'[-_]')).first;
      final instructionRaw = _childText(infoEl, 'instruction');
      final instruction =
          instructionRaw == null ||
              _emptyInstructions.contains(instructionRaw.toLowerCase())
          ? null
          : _formatInstruction(instructionRaw);

      infos.add(
        KnmiCapInfo(
          language: language,
          level: level,
          phenomenon: KnmiWarningPhenomenon.fromAwarenessType(
            params['awareness_type'],
          ),
          onset: onset,
          expires: expires,
          hasExplicitEnd: hasExplicitEnd,
          event: _childText(infoEl, 'event') ?? '',
          headline: _childText(infoEl, 'headline') ?? '',
          description: _childText(infoEl, 'description') ?? '',
          instruction: instruction,
          webUrl: _validatedWebUrl(
            _childText(infoEl, 'web'),
            allowedWebHosts,
          ),
          issuer: _normalizeIssuer(
            _childText(infoEl, 'senderName'),
            defaultIssuer: defaultIssuer,
          ),
          areas: areas,
        ),
      );
    }

    if (infos.isEmpty) return null;
    return KnmiCapAlert(id: id, infos: infos);
  }

  /// Ray-casting point-in-polygon check for WGS 84 `(lat, lon)` coordinates.
  static bool pointInPolygon(
    double lat,
    double lon,
    List<(double, double)> ring,
  ) {
    if (ring.length < 3) return false;

    var minLat = ring.first.$1;
    var maxLat = ring.first.$1;
    var minLon = ring.first.$2;
    var maxLon = ring.first.$2;
    for (final (y, x) in ring) {
      minLat = math.min(minLat, y);
      maxLat = math.max(maxLat, y);
      minLon = math.min(minLon, x);
      maxLon = math.max(maxLon, x);
    }
    if (lat < minLat || lat > maxLat || lon < minLon || lon > maxLon) {
      return false;
    }

    var inside = false;
    for (var i = 0, j = ring.length - 1; i < ring.length; j = i++) {
      final (yi, xi) = ring[i];
      final (yj, xj) = ring[j];
      final crosses = (yi > lat) != (yj > lat);
      if (!crosses) continue;
      final intersectLon = (xj - xi) * (lat - yi) / (yj - yi) + xi;
      if (lon < intersectLon) inside = !inside;
    }
    return inside;
  }

  static String _formatInstruction(String raw) => raw
      .split(RegExp(r'\s*\|\s*'))
      .map((part) => part.trim())
      .where((part) => part.isNotEmpty)
      .join('\n');

  static List<(double, double)> _parsePolygon(String raw) {
    final points = <(double, double)>[];
    for (final token in raw.trim().split(RegExp(r'\s+'))) {
      final comma = token.indexOf(',');
      if (comma <= 0 || comma >= token.length - 1) continue;
      final lat = double.tryParse(token.substring(0, comma));
      final lon = double.tryParse(token.substring(comma + 1));
      if (lat == null || lon == null) continue;
      if (lat.abs() > 90 || lon.abs() > 180) continue;
      points.add((lat, lon));
    }
    return points;
  }

  static String? _validatedWebUrl(String? raw, Set<String> allowedHosts) {
    if (raw == null || raw.isEmpty) return null;
    final uri = Uri.tryParse(raw);
    if (uri == null || uri.scheme != 'https') return null;
    final host = uri.host.toLowerCase();
    final allowed = allowedHosts.any(
      (domain) => host == domain || host.endsWith('.$domain'),
    );
    return allowed ? uri.toString() : null;
  }

  static String? _normalizeIssuer(String? senderName, {String? defaultIssuer}) {
    final trimmed = senderName?.trim();
    if (trimmed == null || trimmed.isEmpty) return defaultIssuer;
    final lower = trimmed.toLowerCase();
    if (lower.contains('knmi')) return 'KNMI';
    if (lower.contains('met office')) return 'Met Office';
    if (lower.contains('environment agency')) return 'Environment Agency';
    return trimmed;
  }

  static DateTime? _parseDate(String? raw) =>
      raw == null ? null : DateTime.tryParse(raw)?.toUtc();

  static Map<String, String> _parameters(XmlElement info) {
    final result = <String, String>{};
    for (final param in _childrenByLocalName(info, 'parameter')) {
      final name = _childText(param, 'valueName');
      final value = _childText(param, 'value');
      if (name != null && value != null) result[name] = value;
    }
    return result;
  }

  static Iterable<XmlElement> _childrenByLocalName(
    XmlElement parent,
    String localName,
  ) => parent.childElements.where((e) => e.localName == localName);

  static Iterable<XmlElement> _descendantsByLocalName(
    XmlElement parent,
    String localName,
  ) => parent.descendantElements.where((e) => e.localName == localName);

  static String? _childText(XmlElement parent, String localName) {
    for (final child in parent.childElements) {
      if (child.localName == localName) {
        final trimmed = child.innerText.trim();
        return trimmed.isEmpty ? null : trimmed;
      }
    }
    return null;
  }
}
