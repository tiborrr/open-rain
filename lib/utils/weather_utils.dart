import 'package:intl/intl.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/models/weather_models.dart';
import '../l10n/l10n.dart';

/// Open-Meteo uses [WMO weather interpretation codes](https://open-meteo.com/en/docs).
/// Icons are drawn from the Material Symbols font (rounded variant) to get
/// dedicated weather glyphs (`rainy_light`, `rainy_heavy`,
/// `weather_mix`, `weather_hail`, …) instead of overloaded Material Icons.
class WeatherUtils {
  static IconData getWeatherIcon(int code, {bool isDay = true}) {
    return switch (code) {
      0 when !isDay => Symbols.clear_night_rounded,
      1 || 2 when !isDay => Symbols.partly_cloudy_night_rounded,
      0 => Symbols.sunny_rounded,
      1 || 2 => Symbols.partly_cloudy_day_rounded,
      3 => Symbols.cloud_rounded,
      45 || 48 => Symbols.foggy_rounded,
      51 || 53 => Symbols.rainy_light_rounded,
      55 => Symbols.rainy_rounded,
      56 || 57 => Symbols.weather_mix_rounded,
      61 => Symbols.rainy_light_rounded,
      63 => Symbols.rainy_rounded,
      65 => Symbols.rainy_heavy_rounded,
      66 || 67 => Symbols.weather_mix_rounded,
      // Snow's own glyphs are dots, which look like rain or drizzle this small.
      71 || 73 || 75 || 85 || 86 => Symbols.ac_unit_rounded,
      77 => Symbols.grain_rounded,
      80 => Symbols.rainy_light_rounded,
      81 => Symbols.rainy_rounded,
      82 => Symbols.rainy_heavy_rounded,
      95 => Symbols.thunderstorm_rounded,
      96 || 99 => Symbols.weather_hail_rounded,
      _ => Symbols.cloud_rounded,
    };
  }

  /// The colour of a weather icon, lighter on a dark theme.
  static Color getWeatherColor(
    int code, {
    Brightness brightness = Brightness.light,
    bool isDay = true,
  }) {
    final color = _lightWeatherColor(code == 0 && !isDay ? 1 : code);
    if (brightness == Brightness.light) return color;
    final hsl = HSLColor.fromColor(color);
    return hsl
        .withLightness(hsl.lightness.clamp(0.72, 1.0))
        .withSaturation(hsl.saturation.clamp(0.0, 0.85))
        .toColor();
  }

  static Color _lightWeatherColor(int code) {
    return switch (code) {
      0 => const Color(0xFFB87A00),
      1 || 2 || 3 => const Color(0xFF565E6D),
      45 || 48 => const Color(0xFF7D8592),
      51 || 53 || 55 => const Color(0xFF4A8FE8),
      56 || 57 => const Color(0xFF5B7FA8),
      61 => const Color(0xFF0056D2),
      63 => const Color(0xFF0048B8),
      65 => const Color(0xFF003898),
      66 || 67 => const Color(0xFF3D6B98),
      71 || 73 || 75 || 85 || 86 => const Color(0xFF007DA0),
      77 => const Color(0xFF6A9EAD),
      80 || 81 || 82 => const Color(0xFF0040A1),
      95 || 96 || 99 => const Color(0xFF4A49C9),
      _ => const Color(0xFF565E6D),
    };
  }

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

  /// Such as `3 (moderate)`.
  static String formatUvIndex(AppLocalizations l10n, double uvIndex) {
    final index = uvIndex.round();
    final level = switch (UvLevel.of(index)) {
      UvLevel.low => l10n.uvLow,
      UvLevel.moderate => l10n.uvModerate,
      UvLevel.high => l10n.uvHigh,
      UvLevel.veryHigh => l10n.uvVeryHigh,
      UvLevel.extreme => l10n.uvExtreme,
    };
    return '$index ($level)';
  }

  /// A number with [digits] decimals in the language's notation (`1.2`,
  /// `1,2`).
  static String formatDecimal(AppLocalizations l10n, double value, int digits) =>
      NumberFormat.decimalPatternDigits(
        locale: l10n.localeName,
        decimalDigits: digits,
      ).format(value);
}
