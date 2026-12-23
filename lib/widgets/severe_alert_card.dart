import 'package:material_ui/material_ui.dart';

import '../domain/models/weather_models.dart';
import '../l10n/l10n.dart';

class SevereAlertCard extends StatelessWidget {
  final WeatherAlert alert;

  const SevereAlertCard({super.key, required this.alert});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final (
      icon,
      containerColor,
      onContainerColor,
      title,
      message,
    ) = switch (alert.kind) {
      WeatherAlertKind.ice => (
        Icons.ac_unit,
        Theme.of(context).colorScheme.errorContainer,
        Theme.of(context).colorScheme.onErrorContainer,
        l10n.iceAlertTitle,
        l10n.iceAlertMessage,
      ),
      WeatherAlertKind.thunderstorm => (
        Icons.thunderstorm_outlined,
        Theme.of(context).colorScheme.errorContainer,
        Theme.of(context).colorScheme.onErrorContainer,
        l10n.stormAlertTitle,
        l10n.stormAlertMessage,
      ),
      WeatherAlertKind.heavyRain => (
        Icons.warning_amber_rounded,
        Theme.of(context).colorScheme.errorContainer,
        Theme.of(context).colorScheme.onErrorContainer,
        l10n.heavyRainAlertTitle,
        l10n.heavyRainAlertMessage,
      ),
      WeatherAlertKind.heat => (
        Icons.info_outline,
        Theme.of(context).colorScheme.secondaryContainer,
        Theme.of(context).colorScheme.onSecondaryContainer,
        l10n.heatAlertTitle,
        l10n.heatAlertMessage,
      ),
    };

    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: containerColor,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          children: [
            Icon(icon, color: onContainerColor, size: 32),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      color: onContainerColor,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    message,
                    style: Theme.of(
                      context,
                    ).textTheme.bodyMedium?.copyWith(color: onContainerColor),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
