import 'package:clock/clock.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/models/rain_outlook.dart';
import '../domain/models/weather_models.dart';
import '../l10n/l10n.dart';
import '../theme.dart';
import '../utils/clock_format.dart';
import '../utils/rain_outlook_text.dart';
import '../utils/weather_units.dart';

/// The headline for [weather], for screen readers of the chart.
String weatherOutlookTitle(
  BuildContext context,
  WeatherData weather, {
  DateTime? nowUtc,
}) => RainOutlookText.of(
  context.l10n,
  ClockFormat.of(context),
  weather,
  nowUtc: nowUtc ?? clock.now().toUtc(),
).title;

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
    final now = nowUtc ?? clock.now().toUtc();
    final format = ClockFormat.of(context);
    final RainOutlookText(:outlook, :type, :title, :detail) = RainOutlookText.of(
      l10n,
      format,
      weather,
      nowUtc: now,
    );
    String formatTime(DateTime utc) =>
        format.at(utc, utcOffset: weather.utcOffset, nowUtc: now);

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
      _ when type == PrecipitationType.snow => Symbols.ac_unit_rounded,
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
            style: text.displaySmall?.copyWith(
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
            style: text.labelSmall?.copyWith(
              fontSize: 10,
              fontWeight: FontWeight.w400,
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
