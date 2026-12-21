import 'package:material_ui/material_ui.dart';

import '../l10n/l10n.dart';
import '../models/weather_models.dart';
import '../theme.dart';
import '../utils/weather_utils.dart';
import 'section_header.dart';

class CurrentConditionsCard extends StatelessWidget {
  final CurrentWeather current;

  const CurrentConditionsCard({
    super.key,
    required this.current,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final conditionColor = WeatherUtils.getWeatherColor(current.weatherCode);
    final description =
        WeatherUtils.getWeatherDescription(l10n, current.weatherCode);

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppTheme.borderRadius),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(l10n.currentlyHeading),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${WeatherUtils.formatDecimal(l10n, current.temperature, 1)}°',
                        style: Theme.of(context).textTheme.displayLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                          height: 1.0,
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(top: 8.0, left: 4.0),
                        child: Text(
                          'C',
                          style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                            color: Theme.of(context).colorScheme.onSurfaceVariant.withValues(alpha: 0.5),
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Icon(
                WeatherUtils.getWeatherIcon(current.weatherCode),
                size: 80,
                color: conditionColor,
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            description,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
          ),
          const SizedBox(height: 20),
          const Divider(height: 1, thickness: 0.5, color: Colors.black12),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _ConditionStat(
                  icon: Icons.water_drop_rounded,
                  label: l10n.humidityLabel,
                  value: '${current.humidity}%',
                  color: const Color(0xFF007AFF),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _ConditionStat(
                  icon: Icons.umbrella_rounded,
                  label: l10n.precipitationLabel,
                  value:
                      '${WeatherUtils.formatDecimal(l10n, current.precipitation, 1)} mm',
                  color: const Color(0xFF0056D2),
                ),
              ),
            ],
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
  final Color color;

  const _ConditionStat({
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return MergeSemantics(
      child: Row(
        children: [
          Icon(icon, size: 20, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant
                        .withValues(alpha: 0.7),
                  ),
                ),
                Text(
                  value,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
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
