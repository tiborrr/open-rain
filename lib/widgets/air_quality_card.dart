import 'package:material_ui/material_ui.dart';

import '../l10n/l10n.dart';
import '../models/weather_models.dart';
import '../theme.dart';
import 'section_header.dart';

class AirQualityCard extends StatelessWidget {
  final AirQuality airQuality;

  const AirQualityCard({super.key, required this.airQuality});

  Color _getAqiColor(int aqi) => switch (aqi) {
        <= 20 => const Color(0xFF00C853), // Deep Green
        <= 40 => const Color(0xFF64DD17), // Light Green
        <= 60 => const Color(0xFFFFD600), // Yellow
        <= 80 => const Color(0xFFFF9100), // Orange
        _ => const Color(0xFFFF1744), // Red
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
    final aqiColor = _getAqiColor(airQuality.aqi);
    final levelName = _levelName(l10n, airQuality.level);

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
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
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
                      backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                      color: aqiColor,
                      strokeCap: StrokeCap.round,
                    ),
                  ),
                  SizedBox(
                    width: 76,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '${airQuality.aqi}',
                            style: Theme.of(context).textTheme.displaySmall?.copyWith(
                              fontWeight: FontWeight.bold,
                              color: Theme.of(context).colorScheme.onSurface,
                            ),
                          ),
                          Text(
                            'AQI',
                            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                              fontWeight: FontWeight.bold,
                              color: Theme.of(context).colorScheme.onSurfaceVariant.withValues(alpha: 0.5),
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
                  color: Theme.of(context).colorScheme.onSurfaceVariant.withValues(alpha: 0.6),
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
                        fontSize: 10,
                        color: Theme.of(context).colorScheme.onSurfaceVariant.withValues(alpha: 0.5),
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
            backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
            color: color,
          ),
        ),
      ],
    );
  }
}
