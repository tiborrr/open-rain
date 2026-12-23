import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/models/radar_fusion.dart';
import '../domain/models/rain_outlook.dart';
import '../domain/models/weather_models.dart';
import '../l10n/l10n.dart';
import '../theme.dart';
import '../utils/clock_format.dart';
import '../utils/precipitation_name.dart';
import '../utils/rain_intensity_scale.dart';
import '../utils/weather_units.dart';

/// The outlook in words, such as "Light rain from 11:05".
String rainOutlookTitle(
  AppLocalizations l10n,
  RainOutlook outlook, {
  required String Function(DateTime utc) formatTime,
  PrecipitationType type = PrecipitationType.rain,
  bool isUncertain = false,
  bool isRadar = false,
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
      start!.isAfter(DateTime.now())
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

/// [rainOutlookTitle] for [weather], with what the hourly forecast knows:
/// whether it is snow or ice, and how likely it is.
String weatherOutlookTitle(
  BuildContext context,
  WeatherData weather, {
  DateTime? nowUtc,
}) {
  final now = nowUtc ?? DateTime.now().toUtc();
  final outlook = RainOutlook.from(weather.minutely, now);
  final isLater = outlook.kind == RainOutlookKind.rainLater;
  final hour = isLater ? weather.hourly.indexAt(outlook.start!) : null;
  final chance = hour == null ? null : weather.hourly.rainChanceAt(hour);
  return rainOutlookTitle(
    context.l10n,
    outlook,
    formatTime: (utc) => ClockFormat.of(
      context,
    ).at(utc, utcOffset: weather.utcOffset, nowUtc: now),
    type: weather.typeAt(isLater ? outlook.start! : now),
    isRadar: weather.minutely.isRadar,
    // The radar sees the rain coming, whatever the model's chance.
    isUncertain:
        !weather.minutely.isRadar &&
        chance != null &&
        chance < likelyRainChance,
  );
}

/// The first thing on the dashboard: will I get wet, and when?
class RainOutlookCard extends StatelessWidget {
  const RainOutlookCard({
    super.key,
    required this.weather,
    this.units = WeatherUnits.metric,
    this.nowUtc,
    this.isRadarLoading = false,
  });

  final WeatherData weather;
  final WeatherUnits units;

  /// True while the radar's answer, which can differ, is still to come.
  final bool isRadarLoading;

  /// The current time; only tests set it.
  final DateTime? nowUtc;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final now = nowUtc ?? DateTime.now().toUtc();
    final outlook = RainOutlook.from(weather.minutely, now);
    final clock = ClockFormat.of(context);

    String formatTime(DateTime utc) =>
        clock.at(utc, utcOffset: weather.utcOffset, nowUtc: now);

    final title = weatherOutlookTitle(context, weather, nowUtc: now);

    /// The hour in which the series ends has no start time of its own left.
    String likelyFrom(({DateTime time, int chance}) rain) =>
        (rain.time == outlook.horizon
        ? l10n.rainLikelyAfter
        : l10n.rainLikelyFrom)(formatTime(rain.time), rain.chance);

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
          : l10n.nextRainChance(formatTime(next.time), next.chance);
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
        (outlook.hasDropsAfter ? l10n.dropsThen : l10n.dryThen)(
          formatTime(end),
          formatTime(next.start),
          shower(next.intensity, next.start, next.end),
        ),
      RainOutlook(:final end?) =>
        outlook.hasDropsAfter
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
      final start when start.isAfter(now) =>
        '${l10n.dropsBeforeFrom(formatTime(start))} · $after',
      _ => '${l10n.dropsBefore} · $after',
    };

    // Old weather says nothing about the temperature now.
    final isCurrent =
        weather.updatedAt == null ||
        now.difference(weather.updatedAt!) <= const Duration(hours: 1);

    final isWet =
        outlook.kind == RainOutlookKind.rainLater ||
        outlook.kind == RainOutlookKind.rainNow;
    final (background, foreground) = isWet
        ? (colors.primaryContainer, colors.onPrimaryContainer)
        : (colors.surfaceContainerLowest, colors.onSurface);
    final icon = switch (outlook.kind) {
      RainOutlookKind.unknown => Symbols.help_rounded,
      RainOutlookKind.dry => Symbols.check_circle_rounded,
      RainOutlookKind.drops => Symbols.water_drop_rounded,
      _ => Icons.umbrella,
    };

    // Large text needs the width.
    final isLargeText = MediaQuery.textScalerOf(context).scale(10) > 13;
    final outlookIcon = Icon(
      icon,
      size: 36,
      color: isWet ? foreground : colors.primary,
    );
    final temperature = isCurrent
        ? Text(
            '${units.degrees(weather.current.temperature)}°',
            semanticsLabel: units.temperature(weather.current.temperature),
            style: text.headlineMedium?.copyWith(
              fontWeight: FontWeight.w600,
              color: foreground,
            ),
          )
        : null;
    final answer = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          // Screen readers tell when the answer changes.
          liveRegion: true,
          child: Text(
            title,
            style: text.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
              color: foreground,
            ),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          detail,
          style: text.bodyMedium?.copyWith(
            color: isWet ? foreground : colors.onSurfaceVariant,
          ),
        ),
        if (weather.minutely.issuedAt ?? weather.updatedAt
            case final updated?) ...[
          const SizedBox(height: 4),
          Text(
            [
              l10n.updatedFrom(
                formatTime(updated),
                weather.minutely.isRadar ? l10n.sourceRadar : 'Open-Meteo',
              ),
              if (isRadarLoading && !weather.minutely.isRadar)
                l10n.loadingRadar,
            ].join(' · '),
            style: text.bodySmall?.copyWith(
              color: isWet ? foreground : colors.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );

    return Semantics(
      container: true,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: AppTheme.card(context).copyWith(color: background),
        child: isLargeText
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [outlookIcon, ?temperature],
                  ),
                  const SizedBox(height: 8),
                  answer,
                ],
              )
            : Row(
                children: [
                  outlookIcon,
                  const SizedBox(width: 16),
                  Expanded(child: answer),
                  if (temperature != null) ...[
                    const SizedBox(width: 12),
                    temperature,
                  ],
                ],
              ),
      ),
    );
  }
}
