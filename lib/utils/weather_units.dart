import '../l10n/l10n.dart';
import 'weather_utils.dart';

/// Units for temperature and wind. Rain is always in mm.
enum WeatherUnits {
  metric,
  imperial;

  /// Whole degrees, such as `7`.
  String degrees(double celsius) => WeatherUtils.formatDegrees(switch (this) {
    metric => celsius,
    imperial => celsius * 9 / 5 + 32,
  });

  /// Whole degrees with the unit, such as `7°C`.
  String temperature(double celsius) => switch (this) {
    metric => '${degrees(celsius)}°C',
    imperial => '${degrees(celsius)}°F',
  };

  /// Wind speed with the unit, such as `18 km/h`.
  String speed(AppLocalizations l10n, double kmh) => switch (this) {
    metric => '${WeatherUtils.formatDecimal(l10n, kmh, 0)} km/h',
    imperial => '${WeatherUtils.formatDecimal(l10n, kmh / 1.609344, 0)} mph',
  };
}
