import '../domain/models/weather_models.dart';

/// Pure rules that turn parsed weather signals into a [WeatherAlert].
abstract final class WeatherAlertAnalyzer {
  WeatherAlertAnalyzer._();

  /// Heavy-rain intensity (mm/h) considered "danger": 5 mm in a 15-min slot.
  static const double _heavyRainMmPerHour = 20.0;

  /// How far ahead to look for heavy rain.
  static const Duration _lookahead = Duration(hours: 2);

  /// Heat-advisory threshold in degrees Celsius.
  static const double _heatAdvisoryC = 35.0;

  /// Older than this, [CurrentWeather] says nothing about now.
  static const Duration _maxCurrentAge = Duration(hours: 1);

  /// Returns the highest-severity alert applicable, or `null` if none fires.
  /// [currentAt] is when [current] came in (UTC).
  static WeatherAlert? analyze({
    required CurrentWeather current,
    required MinutelyForecast minutely,
    required DateTime nowUtc,
    HourlyForecast? hourly,
    DateTime? currentAt,
  }) {
    // Yesterday's thunderstorm is no warning for today.
    final isCurrent =
        currentAt == null || nowUtc.difference(currentAt) <= _maxCurrentAge;
    final horizon = nowUtc.add(_lookahead);
    var hasHeavyRain = false;
    for (var i = 0; i < minutely.times.length; i++) {
      final start = minutely.times[i];
      // Steps that are over do not count: cached weather can be old.
      if (!start.add(minutely.step).isAfter(nowUtc)) continue;
      if (!start.isBefore(horizon)) break;
      if (minutely.precipitation[i] > _heavyRainMmPerHour) hasHeavyRain = true;
    }
    final codes = [
      if (isCurrent) current.weatherCode,
      if (hourly != null)
        for (final (i, start) in hourly.times.indexed)
          if (start.isBefore(horizon) &&
              start.add(const Duration(hours: 1)).isAfter(nowUtc))
            hourly.weatherCodes[i],
    ];
    if (codes.any((c) => PrecipitationType.ofCode(c) == PrecipitationType.ice)) {
      return const WeatherAlert(kind: WeatherAlertKind.ice);
    }
    if (hasHeavyRain) {
      return const WeatherAlert(kind: WeatherAlertKind.heavyRain);
    }
    // WMO codes from 95 are thunderstorms.
    if (codes.any((c) => c >= 95)) {
      return const WeatherAlert(kind: WeatherAlertKind.thunderstorm);
    }

    if (isCurrent && current.temperature > _heatAdvisoryC) {
      return const WeatherAlert(kind: WeatherAlertKind.heat);
    }

    return null;
  }
}
