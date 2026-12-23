import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/models/weather_models.dart';
import '../l10n/l10n.dart';
import '../theme.dart';
import '../utils/weather_units.dart';
import '../utils/weather_utils.dart';
import 'section_header.dart';

class CurrentConditionsCard extends StatelessWidget {
  final CurrentWeather current;

  /// Replaces "currently" when the weather is not current any more.
  final String? heading;
  final WeatherUnits units;

  /// The rain now (mm/h) from the radar, when there is one.
  final double? radarMmPerHour;

  /// The weather to show when the radar knows better than [current].
  final int? weatherCode;

  const CurrentConditionsCard({
    super.key,
    required this.current,
    this.heading,
    this.units = WeatherUnits.metric,
    this.radarMmPerHour,
    this.weatherCode,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final code = weatherCode ?? current.weatherCode;
    final description = WeatherUtils.getWeatherDescription(l10n, code);
    String decimal(double value) => WeatherUtils.formatDecimal(l10n, value, 1);

    final stats = [
      if (current.windSpeed case final wind?)
        _ConditionStat(
          icon: Symbols.air_rounded,
          label: l10n.windLabel,
          value: units.speed(l10n, wind),
        ),
      _ConditionStat(
        icon: Symbols.airwave_rounded,
        label: l10n.gustsLabel,
        value: units.speed(l10n, current.windGust),
      ),
      _ConditionStat(
        icon: Symbols.rainy_rounded,
        label: l10n.currentRainLabel,
        value:
            '${decimal(radarMmPerHour ?? current.precipitationMmPerHour)} mm/h',
      ),
      _ConditionStat(
        icon: Symbols.humidity_percentage_rounded,
        label: l10n.humidityLabel,
        value: '${current.humidity}%',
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
          // Two columns, or one when large text needs the width.
          LayoutBuilder(
            builder: (context, constraints) {
              final scale = MediaQuery.textScalerOf(context).scale(1);
              final columns = constraints.maxWidth >= 240 * scale ? 2 : 1;
              const gap = 12.0;
              final width =
                  (constraints.maxWidth - gap * (columns - 1)) / columns;
              return Wrap(
                spacing: gap,
                runSpacing: 16,
                children: [
                  for (final stat in stats) SizedBox(width: width, child: stat),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

/// A plain label and value. Deliberately no pill or tinted background: it is
/// information, not a button.
class _ConditionStat extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _ConditionStat({
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return MergeSemantics(
      child: Row(
        children: [
          Icon(icon, size: 24, color: theme.colorScheme.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                Text(
                  value,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: theme.colorScheme.onSurface,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
