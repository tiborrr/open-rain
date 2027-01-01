import 'package:clock/clock.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/models/radar_fusion.dart';
import '../domain/models/rain_outlook.dart';
import '../domain/models/weather_models.dart';
import '../l10n/l10n.dart';
import '../theme.dart';
import '../utils/clock_format.dart';
import '../utils/rain_outlook_text.dart';
import '../utils/sky_scene.dart';
import '../utils/weather_units.dart';
import '../utils/weather_utils.dart';
import 'open_umbrella.dart';
import 'sky_backdrop.dart';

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

  /// The answer itself, for tests.
  static const titleKey = ValueKey('rain-outlook-title');

  final WeatherData weather;
  final WeatherUnits units;

  /// True while the radar's answer, which can differ, is still to come.
  final bool isRadarLoading;

  /// The current time; only tests set it.
  final DateTime? nowUtc;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final text = Theme.of(context).textTheme;
    final now = nowUtc ?? clock.now().toUtc();
    final format = ClockFormat.of(context);
    final RainOutlookText(:outlook, :type, :title, :detail) =
        RainOutlookText.of(l10n, format, weather, nowUtc: now);
    String formatTime(DateTime utc) =>
        format.at(utc, utcOffset: weather.utcOffset, nowUtc: now);

    // Old weather says nothing about the temperature now.
    final isCurrent = weather.currentUntil?.isAfter(now) ?? true;
    final icon = switch (outlook.kind) {
      RainOutlookKind.unknown => Symbols.help_rounded,
      RainOutlookKind.dry => Symbols.check_circle_rounded,
      RainOutlookKind.drops => Symbols.water_drop_rounded,
      _ when type == PrecipitationType.snow => Symbols.ac_unit_rounded,
      _ => Icons.umbrella,
    };

    // Large text needs the width.
    final isLargeText = MediaQuery.textScalerOf(context).scale(10) > 13;
    final scene = SkyScene.from(
      weather,
      outlook: outlook,
      type: type,
      nowUtc: now,
    );
    // Open when it rains, closed when that is for later.
    final isOpen =
        outlook.kind == RainOutlookKind.rainNow && icon == Icons.umbrella;
    final outlookIcon = isOpen
        ? OpenUmbrella(size: 36, scene: scene)
        : Icon(icon, size: 30, color: Colors.white);
    final answer = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          // Screen readers tell when the answer changes.
          liveRegion: true,
          child: Text(
            title,
            key: titleKey,
            style: text.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
              color: Colors.white,
            ),
          ),
        ),
        const SizedBox(height: 2),
        Text(detail, style: text.bodyMedium?.copyWith(color: _softWhite)),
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
              color: _softWhite,
            ),
          ),
        ],
      ],
    );

    return Semantics(
      container: true,
      child: Container(
        width: double.infinity,
        decoration: AppTheme.card(context),
        clipBehavior: Clip.antiAlias,
        child: SkyBackdrop(
          scene: scene,
          artSize: _artSize,
          child: Container(
            // The answer has a calmer part of the sky. It gets darker slowly, or
            // there is a line across the sky.
            decoration: isCurrent
                ? const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0x00001026), Color(0x33001026)],
                      stops: [0.25, 0.65],
                    ),
                  )
                : null,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (isCurrent)
                  // At least as high as the sky next to it.
                  Container(
                    constraints: BoxConstraints(minHeight: _artSize.height),
                    padding: const EdgeInsets.fromLTRB(16, 14, 156, 14),
                    child: _now(
                      context,
                      now,
                      isRaining: outlook.kind == RainOutlookKind.rainNow,
                    ),
                  ),
                Padding(
                  // Room for what lies on the ground.
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 22),
                  child: isLargeText
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 8,
                          children: [outlookIcon, answer],
                        )
                      : Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          // The text starts at the same place for every icon.
                          spacing: isOpen ? 6 : 12,
                          children: [
                            outlookIcon,
                            Expanded(child: answer),
                          ],
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Where the sun, the moon and the clouds are.
  static const _artSize = Size(200, 164);

  static final _softWhite = Colors.white.withValues(alpha: 0.92);

  /// How it is outside: the temperature and the sky.
  Widget _now(BuildContext context, DateTime now, {required bool isRaining}) {
    final l10n = context.l10n;
    final text = Theme.of(context).textTheme;
    final current = weather.current;
    final code = weather.codeNow(now);
    final daily = weather.daily;
    final day = daily.indexOn(now);
    final small = text.bodyMedium?.copyWith(color: _softWhite);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            '${units.degrees(current.temperature)}°',
            semanticsLabel: units.temperature(current.temperature),
            style: text.displayLarge?.copyWith(
              fontSize: 88,
              fontWeight: FontWeight.w500,
              height: 1,
              letterSpacing: -4,
              color: Colors.white,
            ),
          ),
        ),
        // What falls is for the headline to say.
        if (!isRaining && code < 51)
          Text(
            WeatherUtils.getWeatherDescription(l10n, code),
            style: text.titleMedium?.copyWith(
              fontWeight: FontWeight.w600,
              color: Colors.white,
            ),
          ),
        if (current.feelsLike case final feelsLike?)
          Text(l10n.feelsLike(units.degrees(feelsLike)), style: small),
        if (day != null)
          Semantics(
            label: l10n.highAndLow(
              units.temperature(daily.maxTemps[day]),
              units.temperature(daily.minTemps[day]),
            ),
            excludeSemantics: true,
            child: Wrap(
              spacing: 8,
              children: [
                for (final (icon, celsius) in [
                  (Icons.arrow_upward, daily.maxTemps[day]),
                  (Icons.arrow_downward, daily.minTemps[day]),
                ])
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 2,
                    children: [
                      Icon(icon, size: 14, color: _softWhite),
                      Text('${units.degrees(celsius)}°', style: small),
                    ],
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
