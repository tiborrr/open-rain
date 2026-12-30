import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/models/weather_models.dart';
import '../l10n/l10n.dart';
import '../utils/clock_format.dart';

/// When the sun rises and sets on [day], on the clock of the place.
List<WeatherStat> sunTimeStats(
  BuildContext context,
  DayDetails day,
  Duration utcOffset,
) {
  final format = ClockFormat.of(context);
  return [
    if (day.sunrise case final sunrise?)
      WeatherStat(
        icon: Symbols.wb_twilight_rounded,
        label: context.l10n.sunriseLabel,
        value: format.time(sunrise.add(utcOffset)),
      ),
    if (day.sunset case final sunset?)
      WeatherStat(
        icon: Symbols.water_lux_rounded,
        label: context.l10n.sunsetLabel,
        value: format.time(sunset.add(utcOffset)),
      ),
  ];
}

/// Plain labels and values in two columns, or in one when large text needs the
/// width.
class WeatherStatGrid extends StatelessWidget {
  const WeatherStatGrid(this.stats, {super.key});

  final List<WeatherStat> stats;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final scale = MediaQuery.textScalerOf(context).scale(1);
      final columns = constraints.maxWidth >= 240 * scale ? 2 : 1;
      const gap = 12.0;
      final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
      return Wrap(
        spacing: gap,
        runSpacing: 16,
        children: [
          for (final stat in stats) SizedBox(width: width, child: stat),
        ],
      );
    },
  );
}

/// A plain label and value. Deliberately no pill or tinted background: it is
/// information, not a button.
class WeatherStat extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const WeatherStat({
    super.key,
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
