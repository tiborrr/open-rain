import 'package:flutter/foundation.dart';

import 'weather_models.dart';

/// Official KNMI / MeteoAlarm warning colour levels.
///
/// Green (awareness level 1 / no warning) is not represented here.
enum KnmiWarningLevel {
  /// Code yellow (awareness level 2 / Moderate).
  yellow(2),

  /// Code orange (awareness level 3 / Severe).
  orange(3),

  /// Code red (awareness level 4 / Extreme).
  red(4);

  const KnmiWarningLevel(this.rank);

  /// Numeric MeteoAlarm awareness level (higher is more severe).
  final int rank;

  /// Parses CAP `awareness_level` values such as `"2; yellow; Moderate"`.
  /// Returns `null` for green/minor or unrecognised levels.
  static KnmiWarningLevel? tryParseAwarenessLevel(String? raw) {
    if (raw == null) return null;
    final lower = raw.trim().toLowerCase();
    if (lower.isEmpty) return null;
    final code = lower.split(';').first.trim();
    return switch (code) {
      '2' => yellow,
      '3' => orange,
      '4' => red,
      _ => lower.contains('red')
          ? red
          : lower.contains('orange')
          ? orange
          : lower.contains('yellow')
          ? yellow
          : null,
    };
  }

  /// Fallback parser for CAP `<severity>` when `awareness_level` is missing.
  static KnmiWarningLevel? tryParseSeverity(String? raw) {
    if (raw == null) return null;
    return switch (raw.trim().toLowerCase()) {
      'moderate' => yellow,
      'severe' => orange,
      'extreme' => red,
      _ => null,
    };
  }

  static KnmiWarningLevel? tryParseName(String? name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }
}

/// Weather hazard type from KNMI / MeteoAlarm CAP `awareness_type`.
enum KnmiWarningPhenomenon {
  wind,
  snowIce,
  thunderstorm,
  fog,
  heat,
  cold,
  coastal,
  forestFire,
  rain,
  other;

  /// Parses CAP `awareness_type` values such as `"1; Wind"` or `"2; snow-ice"`.
  static KnmiWarningPhenomenon fromAwarenessType(String? raw) {
    if (raw == null) return other;
    final code = raw.trim().split(';').first.trim();
    return switch (code) {
      '1' => wind,
      '2' => snowIce,
      '3' => thunderstorm,
      '4' => fog,
      '5' => heat,
      '6' => cold,
      '7' => coastal,
      '8' => forestFire,
      '10' || '12' || '13' => rain,
      _ => other,
    };
  }

  static KnmiWarningPhenomenon fromName(String? name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return other;
  }
}

/// Localized official KNMI text fields for one language of a [KnmiWarning].
@immutable
class KnmiWarningText {
  const KnmiWarningText({
    required this.event,
    required this.headline,
    required this.description,
    this.instruction,
    this.areaName,
  });

  final String event;
  final String headline;
  final String description;
  final String? instruction;
  final String? areaName;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is KnmiWarningText &&
          runtimeType == other.runtimeType &&
          event == other.event &&
          headline == other.headline &&
          description == other.description &&
          instruction == other.instruction &&
          areaName == other.areaName;

  @override
  int get hashCode =>
      Object.hash(event, headline, description, instruction, areaName);
}

/// An official weather warning active or upcoming at a location.
@immutable
class KnmiWarning {
  const KnmiWarning({
    required this.id,
    required this.level,
    required this.phenomenon,
    required this.onset,
    required this.expires,
    required this.texts,
    this.hasExplicitEnd = true,
    this.webUrl,
    this.issuer,
  });

  final String id;
  final KnmiWarningLevel level;
  final KnmiWarningPhenomenon phenomenon;

  /// When the warning takes effect (UTC).
  final DateTime onset;

  /// When the warning ends or the CAP message lapses (UTC).
  final DateTime expires;

  /// False for open-ended KNMI alerts whose `<expires>` is only a rolling
  /// 24-hour message expiry (`sent + 24h`) rather than an announced end time.
  final bool hasExplicitEnd;

  /// Official texts keyed by 2-letter lowercase language code (`'nl'`, `'en'`).
  final Map<String, KnmiWarningText> texts;

  /// Validated link to the official warning page, if provided.
  final String? webUrl;

  /// Issuing agency (for example `'KNMI'`, `'Met Office'`, `'Environment Agency'`).
  /// `null` defaults to `'KNMI'` for backwards compatibility.
  final String? issuer;

  /// Human-readable issuing agency label shown on the warning card.
  String get displayIssuer => issuer ?? 'KNMI';

  /// Whether this warning was issued by KNMI (uses Dutch Code yellow/orange/red).
  bool get isKnmi => issuer == null || issuer == 'KNMI';

  /// Whether the warning is currently in effect at [nowUtc].
  bool isActiveAt(DateTime nowUtc) =>
      !onset.isAfter(nowUtc) && expires.isAfter(nowUtc);

  /// Whether the warning has not yet expired at [nowUtc].
  bool isCurrentAt(DateTime nowUtc) => expires.isAfter(nowUtc);

  /// Returns the best matching official text for [languageCode].
  ///
  /// Uses Dutch for Dutch locales and English for all other locales, falling
  /// back to whichever language KNMI provided.
  KnmiWarningText? textFor(String languageCode) {
    final code = languageCode.toLowerCase().split(RegExp(r'[-_]')).first;
    return texts[code] ??
        texts['en'] ??
        texts['nl'] ??
        (texts.isNotEmpty ? texts.values.first : null);
  }

  /// Whether this official KNMI warning already covers the same hazard as a
  /// locally computed [WeatherAlertKind] within its 2-hour lookahead window.
  bool coversLocalAlertAt(WeatherAlertKind kind, DateTime nowUtc) =>
      isCurrentAt(nowUtc) &&
      !onset.isAfter(nowUtc.add(const Duration(hours: 2))) &&
      coversAlertKind(kind);

  /// Whether this warning's phenomenon matches [kind].
  bool coversAlertKind(WeatherAlertKind kind) => switch (kind) {
    WeatherAlertKind.ice => phenomenon == KnmiWarningPhenomenon.snowIce,
    WeatherAlertKind.thunderstorm =>
      phenomenon == KnmiWarningPhenomenon.thunderstorm,
    WeatherAlertKind.heavyRain => phenomenon == KnmiWarningPhenomenon.rain,
    WeatherAlertKind.heat => phenomenon == KnmiWarningPhenomenon.heat,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is KnmiWarning &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          level == other.level &&
          phenomenon == other.phenomenon &&
          onset == other.onset &&
          expires == other.expires &&
          hasExplicitEnd == other.hasExplicitEnd &&
          mapEquals(texts, other.texts) &&
          webUrl == other.webUrl &&
          issuer == other.issuer;

  @override
  int get hashCode => Object.hash(
    id,
    level,
    phenomenon,
    onset,
    expires,
    hasExplicitEnd,
    Object.hashAllUnordered(texts.entries.map((e) => Object.hash(e.key, e.value))),
    webUrl,
    issuer,
  );
}
