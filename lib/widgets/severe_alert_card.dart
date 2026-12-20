import 'package:material_ui/material_ui.dart';
import '../models/weather_models.dart';

class SevereAlertCard extends StatelessWidget {
  final WeatherAlert alert;

  const SevereAlertCard({super.key, required this.alert});

  @override
  Widget build(BuildContext context) {
    final (icon, containerColor, onContainerColor) = switch (alert.type) {
      'danger' => (
        Icons.warning_amber_rounded,
        Theme.of(context).colorScheme.errorContainer,
        Theme.of(context).colorScheme.onErrorContainer,
      ),
      'warning' => (
        Icons.info_outline,
        Theme.of(context).colorScheme.secondaryContainer,
        Theme.of(context).colorScheme.onSecondaryContainer,
      ),
      _ => (
        Icons.notifications_none,
        Theme.of(context).colorScheme.secondaryContainer,
        Theme.of(context).colorScheme.onSecondaryContainer,
      ),
    };

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: containerColor,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Icon(
            icon,
            color: onContainerColor,
            size: 32,
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  alert.title,
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        color: onContainerColor,
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const SizedBox(height: 4),
                Text(
                  alert.message,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: onContainerColor,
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
