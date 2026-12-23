import 'dart:ui' show Locale;

import '../l10n/l10n.dart';
import 'weather_utils.dart';

/// Units for temperature, wind and rain.
enum WeatherUnits {
  metric,
  imperial;

  /// What people use where the device is set to. The United Kingdom has mph, but
  /// Celsius and mm, so it gets the metric units.
  static WeatherUnits forLocale(Locale locale) =>
      const {'US', 'PR', 'GU', 'VI'}.contains(locale.countryCode)
      ? imperial
      : metric;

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

  /// An amount of rain, such as `1.2 mm`.
  String rain(AppLocalizations l10n, double mm) => switch (this) {
    metric => '${WeatherUtils.formatDecimal(l10n, mm, 1)} mm',
    imperial => '${WeatherUtils.formatDecimal(l10n, mm / _mmPerInch, 2)} in',
  };

  /// How hard it rains, such as `1.2 mm/h`.
  String rainRate(AppLocalizations l10n, double mmPerHour) =>
      '${rain(l10n, mmPerHour)}/h';

  /// The same without the unit, for the legend of the radar.
  String rainStep(AppLocalizations l10n, double mm) {
    final value = this == metric ? mm : mm / _mmPerInch;
    return WeatherUtils.formatDecimal(l10n, value, switch (value) {
      < 0.01 => 3,
      < 1 => this == imperial ? 2 : 1,
      _ => this == imperial ? 1 : 0,
    });
  }

  String get rainRateUnit => this == metric ? 'mm/h' : 'in/h';

  static const _mmPerInch = 25.4;

  /// Wind speed with the unit, such as `18 km/h`.
  String speed(AppLocalizations l10n, double kmh) => switch (this) {
    metric => '${WeatherUtils.formatDecimal(l10n, kmh, 0)} km/h',
    imperial => '${WeatherUtils.formatDecimal(l10n, kmh / 1.609344, 0)} mph',
  };
}
