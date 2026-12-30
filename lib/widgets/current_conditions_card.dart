import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/models/weather_models.dart';
import '../l10n/l10n.dart';
import '../theme.dart';
import '../utils/weather_units.dart';
import '../utils/weather_utils.dart';
import 'section_header.dart';
import 'weather_stats.dart';

class CurrentConditionsCard extends StatelessWidget {
  final CurrentWeather current;

  /// Replaces "currently" when the weather is not current any more.
  final String? heading;
  final WeatherUnits units;

  /// The rain now (mm/h) from the radar, when there is one.
  final double? radarMmPerHour;

  /// The weather to show when the radar knows better than [current].
  final int? weatherCode;

  /// For the sun times of today.
  final DayDetails today;
  final Duration utcOffset;

  const CurrentConditionsCard({
    super.key,
    required this.current,
    this.heading,
    this.units = WeatherUnits.metric,
    this.radarMmPerHour,
    this.weatherCode,
    this.today = const DayDetails(),
    this.utcOffset = Duration.zero,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final code = weatherCode ?? current.weatherCode;
    final description = WeatherUtils.getWeatherDescription(l10n, code);

    final stats = [
      if (current.windSpeed case final wind?)
        WeatherStat(
          icon: Symbols.air_rounded,
          label: l10n.windLabel,
          value: units.speed(l10n, wind),
        ),
      WeatherStat(
        icon: Symbols.airwave_rounded,
        label: l10n.gustsLabel,
        value: units.speed(l10n, current.windGust),
      ),
      WeatherStat(
        icon: Symbols.rainy_rounded,
        label: l10n.currentRainLabel,
        value: units.rainRate(
          l10n,
          radarMmPerHour ?? current.precipitationMmPerHour,
        ),
      ),
      WeatherStat(
        icon: Symbols.humidity_percentage_rounded,
        label: l10n.humidityLabel,
        value: WeatherUtils.formatPercent(l10n, current.humidity),
      ),
      ...sunTimeStats(context, today, utcOffset),
      if (current.uvIndex case final uvIndex?)
        WeatherStat(
          icon: Symbols.light_mode_rounded,
          label: l10n.uvIndexLabel,
          value: WeatherUtils.formatUvIndex(l10n, uvIndex),
        ),
    ];

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: AppTheme.card(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(heading ?? l10n.currentlyHeading),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        units.temperature(current.temperature),
                        style: theme.textTheme.displayMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: colors.onSurface,
                        ),
                      ),
                    ),
                    Text(
                      description,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: colors.onSurface,
                      ),
                    ),
                    if (current.feelsLike case final feelsLike?)
                      Text(
                        l10n.feelsLike(units.degrees(feelsLike)),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              Icon(
                WeatherUtils.getWeatherIcon(code, isDay: current.isDay),
                size: 72,
                color: WeatherUtils.getWeatherColor(
                  code,
                  brightness: theme.brightness,
                  isDay: current.isDay,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          const Divider(),
          const SizedBox(height: 16),
          WeatherStatGrid(stats),
        ],
      ),
    );
  }
}
