import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';

import '../domain/models/radar_fusion.dart';
import '../domain/models/rain_outlook.dart';
import '../domain/models/weather_models.dart';
import '../l10n/l10n.dart';
import 'clock_format.dart';
import 'precipitation_name.dart';
import 'rain_intensity_scale.dart';

/// The outlook in words, such as "Light rain from 11:05".
String rainOutlookTitle(
  AppLocalizations l10n,
  RainOutlook outlook, {
  required String Function(DateTime utc) formatTime,
  PrecipitationType type = PrecipitationType.rain,
  bool isUncertain = false,
  bool isRadar = false,
  DateTime? nowUtc,
}) {
  final precipitation = precipitationName(
    l10n,
    outlook.intensityNow ?? outlook.intensity,
    type: type,
  );
  return switch (outlook) {
    RainOutlook(kind: RainOutlookKind.unknown) => l10n.rainOutlookUnknown,
    RainOutlook(kind: RainOutlookKind.dry, :final horizon) => l10n.dryUntil(
      formatTime(horizon!),
    ),
    RainOutlook(kind: RainOutlookKind.drops, :final start) =>
      start!.isAfter(nowUtc ?? clock.now())
          ? l10n.dropsFrom(formatTime(start))
          : (isRadar ? l10n.dropsOnRadar : l10n.dropsNow),
    RainOutlook(kind: RainOutlookKind.rainLater, :final start) =>
      isUncertain
          ? l10n.rainPossibleFrom(precipitation, formatTime(start!))
          : l10n.rainFrom(precipitation, formatTime(start!)),
    RainOutlook(kind: RainOutlookKind.rainNow) => l10n.rainNow(precipitation),
  };
}

/// For the middle of a sentence.
String _lowerFirst(String text) =>
    text.isEmpty ? text : text[0].toLowerCase() + text.substring(1);

/// The answer to "will I get wet, and when?" in words. The dashboard and the
/// home screen widget both use it, so they agree.
@immutable
class RainOutlookText {
  const RainOutlookText._({
    required this.outlook,
    required this.type,
    required this.title,
    required this.detail,
    required this.brief,
  });

  final RainOutlook outlook;

  /// What falls, for the icon.
  final PrecipitationType type;

  /// Such as "Light rain from 11:05".
  final String title;

  /// What comes after that, such as "Dry from about 11:40".
  final String detail;

  /// Only when the rain is over, for the home screen widget. Empty when the
  /// title says enough.
  final String brief;

  /// The outlook for [weather] at [nowUtc], with what the hourly forecast
  /// knows: whether it is snow or ice, and how likely it is.
  factory RainOutlookText.of(
    AppLocalizations l10n,
    ClockFormat clock,
    WeatherData weather, {
    required DateTime nowUtc,
  }) {
    final outlook = RainOutlook.from(weather.minutely, nowUtc);
    String formatTime(DateTime utc) =>
        clock.at(utc, utcOffset: weather.utcOffset, nowUtc: nowUtc);

    final isLater = outlook.kind == RainOutlookKind.rainLater;
    final hour = isLater ? weather.hourly.indexAt(outlook.start!) : null;
    final chance = hour == null ? null : weather.hourly.rainChanceAt(hour);
    final type = weather.typeAt(isLater ? outlook.start! : nowUtc);
    final title = rainOutlookTitle(
      l10n,
      outlook,
      formatTime: formatTime,
      type: type,
      isRadar: weather.minutely.isRadar,
      // The radar sees the rain coming, whatever the model's chance.
      isUncertain:
          !weather.minutely.isRadar &&
          chance != null &&
          chance < likelyRainChance,
      nowUtc: nowUtc,
    );

    /// The hour in which the series ends has no start time of its own left.
    String likelyFrom(({DateTime time, int chance}) rain) =>
        (rain.time == outlook.horizon
        ? l10n.rainLikelyAfter
        : l10n.rainLikelyFrom)(
          weather.typeAt(rain.time).name,
          formatTime(rain.time),
          rain.chance,
        );

    /// Rain that is likely after the series ends.
    String? likelyRain() {
      final next = nextLikelyRain(weather.hourly, afterUtc: outlook.horizon!);
      return next == null || next.chance < likelyRainChance
          ? null
          : likelyFrom(next);
    }

    /// The next real chance of rain, or [otherwise].
    String nextRain({required String otherwise}) {
      final next = nextLikelyRain(weather.hourly, afterUtc: outlook.horizon!);
      return next == null
          ? otherwise
          : next.chance >= likelyRainChance
          ? likelyFrom(next)
          : l10n.nextRainChance(
              weather.typeAt(next.time).name,
              formatTime(next.time),
              next.chance,
            );
    }

    /// Such as "light rain until 14:35".
    String shower(RainIntensity intensity, DateTime start, DateTime? end) {
      final precipitation = _lowerFirst(
        precipitationName(l10n, intensity, type: weather.typeAt(start)),
      );
      return end == null
          ? precipitation
          : l10n.precipitationUntil(precipitation, formatTime(end));
    }

    // Drops before and after the rain are one fact, not two.
    final hasDropsAround = outlook.dropsStart != null && outlook.hasDropsAfter;
    final after = switch (outlook) {
      RainOutlook(kind: RainOutlookKind.unknown) =>
        l10n.rainOutlookUnknownDetail,
      RainOutlook(kind: RainOutlookKind.dry) => nextRain(
        otherwise: l10n.dryNext24Hours,
      ),
      RainOutlook(kind: RainOutlookKind.drops, :final horizon) => nextRain(
        otherwise: l10n.dropsDetail(formatTime(horizon!)),
      ),
      RainOutlook(:final end?, :final next?) =>
        (hasDropsAround
            ? l10n.dropsBeforeAndThen
            : outlook.hasDropsAfter
            ? l10n.dropsThen
            : l10n.dryThen)(
          formatTime(end),
          formatTime(next.start),
          shower(next.intensity, next.start, next.end),
        ),
      RainOutlook(:final end?) =>
        hasDropsAround
            ? l10n.rainUntilAbout(formatTime(end))
            : outlook.hasDropsAfter
            ? l10n.untilThenDrops(formatTime(end))
            : [l10n.dryFrom(formatTime(end)), ?likelyRain()].join(' · '),
      RainOutlook(:final horizon) => l10n.rainLastsUntil(formatTime(horizon!)),
    };

    final isGettingHeavier =
        outlook.intensityNow != null &&
        outlook.intensityNow != outlook.intensity;
    final detail = switch (outlook.dropsStart) {
      null when isGettingHeavier =>
        '${l10n.heavierAround(precipitationName(l10n, outlook.intensity, type: weather.typeAt(outlook.peakAt!)), formatTime(outlook.peakAt!))} · $after',
      null => after,
      _ when hasDropsAround && outlook.next != null => after,
      final start when start.isAfter(nowUtc) =>
        '${l10n.dropsBeforeFrom(formatTime(start))} · $after',
      _ => '${l10n.dropsBefore} · $after',
    };
    final brief = switch (outlook) {
      RainOutlook(kind: RainOutlookKind.unknown) => detail,
      RainOutlook(kind: RainOutlookKind.dry || RainOutlookKind.drops) => '',
      RainOutlook(:final end?) =>
        // Not "dry" when another shower follows.
        (outlook.hasDropsAfter || outlook.next != null
            ? l10n.rainUntilAbout
            : l10n.dryFrom)(formatTime(end)),
      _ => after,
    };
    return RainOutlookText._(
      outlook: outlook,
      type: type,
      title: title,
      detail: detail,
      brief: brief,
    );
  }
}
