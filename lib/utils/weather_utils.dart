import 'dart:math' as math;

import 'package:intl/intl.dart';

import '../domain/models/weather_models.dart';
import '../l10n/l10n.dart';

/// Open-Meteo uses [WMO weather interpretation codes](https://open-meteo.com/en/docs).
class WeatherUtils {
  static String getWeatherDescription(AppLocalizations l10n, int code) {
    return switch (code) {
      0 => l10n.weatherClearSky,
      1 => l10n.weatherMainlyClear,
      2 => l10n.weatherPartlyCloudy,
      3 => l10n.weatherOvercast,
      45 => l10n.weatherFog,
      48 => l10n.weatherRimeFog,
      51 => l10n.weatherLightDrizzle,
      53 => l10n.weatherModerateDrizzle,
      55 => l10n.weatherHeavyDrizzle,
      56 => l10n.weatherLightFreezingDrizzle,
      57 => l10n.weatherDenseFreezingDrizzle,
      61 => l10n.weatherLightRain,
      63 => l10n.weatherModerateRain,
      65 => l10n.weatherHeavyRain,
      66 => l10n.weatherLightFreezingRain,
      67 => l10n.weatherHeavyFreezingRain,
      71 => l10n.weatherLightSnow,
      73 => l10n.weatherModerateSnow,
      75 => l10n.weatherHeavySnow,
      77 => l10n.weatherSnowGrains,
      80 => l10n.weatherLightRainShowers,
      81 => l10n.weatherModerateRainShowers,
      82 => l10n.weatherViolentRainShowers,
      85 => l10n.weatherLightSnowShowers,
      86 => l10n.weatherHeavySnowShowers,
      95 => l10n.weatherThunderstorm,
      96 => l10n.weatherThunderstormAndHail,
      99 => l10n.weatherSevereThunderstormAndHail,
      _ => l10n.weatherCloudy,
    };
  }

  /// Whole degrees, without the "-0" that rounding -0.4 would give.
  static String formatDegrees(double value) => '${value.round()}';

  /// Whole percents in the language's notation (`68%`, `68 %`).
  static String formatPercent(AppLocalizations l10n, int percent) =>
      NumberFormat.percentPattern(l10n.localeName).format(percent / 100);

  /// Such as `moderate`.
  static String uvLevelName(AppLocalizations l10n, int index) =>
      switch (UvLevel.of(index)) {
        UvLevel.low => l10n.uvLow,
        UvLevel.moderate => l10n.uvModerate,
        UvLevel.high => l10n.uvHigh,
        UvLevel.veryHigh => l10n.uvVeryHigh,
        UvLevel.extreme => l10n.uvExtreme,
      };

  /// The temperature (°C) at which this air forms dew (Magnus formula).
  /// [humidity] is above 0 %.
  static double dewPoint(double temperature, int humidity) {
    final gamma =
        math.log(humidity / 100) + 17.62 * temperature / (243.12 + temperature);
    return 243.12 * gamma / (17.62 - gamma);
  }

  /// A number with [digits] decimals in the language's notation (`1.2`,
  /// `1,2`).
  static String formatDecimal(AppLocalizations l10n, double value, int digits) =>
      NumberFormat.decimalPatternDigits(
        locale: l10n.localeName,
        decimalDigits: digits,
      ).format(value);
}
