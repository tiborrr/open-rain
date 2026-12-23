import 'package:material_ui/material_ui.dart';

import '../domain/models/weather_models.dart';
import '../l10n/l10n.dart';
import '../theme.dart';
import 'section_header.dart';

class AirQualityCard extends StatelessWidget {
  final AirQuality airQuality;

  const AirQualityCard({super.key, required this.airQuality});

  /// The band's colour, with enough contrast on the card in both themes.
  static Color _levelColor(AirQualityLevel level, Brightness brightness) =>
      brightness == Brightness.dark
      ? switch (level) {
          AirQualityLevel.good => const Color(0xFF5DD68A),
          AirQualityLevel.fair => const Color(0xFFA5D65D),
          AirQualityLevel.moderate => const Color(0xFFF2C94C),
          AirQualityLevel.poor => const Color(0xFFFFA45C),
          AirQualityLevel.veryPoor => const Color(0xFFFF8A80),
        }
      : switch (level) {
          AirQualityLevel.good => const Color(0xFF1B7F3B),
          AirQualityLevel.fair => const Color(0xFF4F7A12),
          AirQualityLevel.moderate => const Color(0xFF9A6A00),
          AirQualityLevel.poor => const Color(0xFFB84A00),
          AirQualityLevel.veryPoor => const Color(0xFFC01C28),
        };

  static String _levelName(AppLocalizations l10n, AirQualityLevel level) =>
      switch (level) {
        AirQualityLevel.good => l10n.airQualityLevelGood,
        AirQualityLevel.fair => l10n.airQualityLevelFair,
        AirQualityLevel.moderate => l10n.airQualityLevelModerate,
        AirQualityLevel.poor => l10n.airQualityLevelPoor,
        AirQualityLevel.veryPoor => l10n.airQualityLevelVeryPoor,
      };

  static String _advice(AppLocalizations l10n, AirQualityLevel level) =>
      switch (level) {
        AirQualityLevel.good => l10n.airQualityGood,
        AirQualityLevel.fair => l10n.airQualityFair,
        AirQualityLevel.moderate => l10n.airQualityModerate,
        AirQualityLevel.poor => l10n.airQualityPoor,
        AirQualityLevel.veryPoor => l10n.airQualityVeryPoor,
      };

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final aqiColor = _levelColor(
      airQuality.level,
      Theme.of(context).brightness,
    );
    final levelName = _levelName(l10n, airQuality.level);

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: AppTheme.card(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // A Wrap, so a long category moves under the heading. Full width,
          // or a Wrap shrinks to its children and spaceBetween does nothing.
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 4,
              children: [
                SectionHeader(l10n.airQualityHeading),
                // The category, not a control: a colour key and plain text.
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: aqiColor,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        levelName,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelMedium
                            ?.copyWith(
                              fontWeight: FontWeight.bold,
                              color: Theme.of(
                                context,
                              ).colorScheme.onSurfaceVariant,
                            ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          Row(
            children: [
              // Circular Gauge
              Semantics(
                label: l10n.airQualityIndexSemantics(airQuality.aqi, levelName),
                excludeSemantics: true,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    SizedBox(
                      width: 100,
                      height: 100,
                      child: CircularProgressIndicator(
                        value: airQuality.aqi / 100,
                        strokeWidth: 10,
                        backgroundColor: Theme.of(
                          context,
                        ).colorScheme.surfaceContainerHighest,
                        color: aqiColor,
                        strokeCap: StrokeCap.round,
                      ),
                    ),
                    SizedBox(
                      // Inside the ring, also with large text.
                      width: 66,
                      height: 58,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '${airQuality.aqi}',
                              style: Theme.of(context).textTheme.displaySmall
                                  ?.copyWith(
                                    fontWeight: FontWeight.bold,
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.onSurface,
                                  ),
                            ),
                            Text(
                              'AQI',
                              style: Theme.of(context).textTheme.labelSmall
                                  ?.copyWith(
                                    fontWeight: FontWeight.bold,
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.onSurfaceVariant,
                                  ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 20),
              // Pollutants Column
              Expanded(
                child: Column(
                  children: [
                    _PollutantProgressRow(
                      label: 'PM2.5',
                      value: airQuality.pm2_5,
                      unit: 'µg/m³',
                      maxValue: 50,
                      color: aqiColor,
                    ),
                    const SizedBox(height: 16),
                    _PollutantProgressRow(
                      label: l10n.ozone,
                      value: airQuality.ozone,
                      unit: 'µg/m³',
                      maxValue: 180,
                      color: aqiColor,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          // Advice as plain text: a tinted box here read as a button.
          Row(
            children: [
              Icon(
                airQuality.aqi <= 40 ? Icons.check_circle : Icons.info_outline,
                color: aqiColor,
                size: 20,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  _advice(l10n, airQuality.level),
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    height: 1.4,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PollutantProgressRow extends StatelessWidget {
  final String label;
  final double value;
  final String unit;
  final double maxValue;
  final Color color;

  const _PollutantProgressRow({
    required this.label,
    required this.value,
    required this.unit,
    required this.maxValue,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Flexible(
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(
                      value.toStringAsFixed(0),
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(width: 2),
                    Text(
                      unit,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: (value / maxValue).clamp(0.0, 1.0),
            minHeight: 4,
            backgroundColor: Theme.of(
              context,
            ).colorScheme.surfaceContainerHighest,
            color: color,
          ),
        ),
      ],
    );
  }
}
