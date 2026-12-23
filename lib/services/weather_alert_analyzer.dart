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

  /// Returns the highest-severity alert applicable, or `null` if none fires.
  static WeatherAlert? analyze({
    required CurrentWeather current,
    required MinutelyForecast minutely,
    required DateTime nowUtc,
    HourlyForecast? hourly,
  }) {
    final horizon = nowUtc.add(_lookahead);
    var hasHeavyRain = false;
    for (var i = 0; i < minutely.times.length; i++) {
      final start = minutely.times[i];
      // Steps that are over do not count: cached weather can be old.
      if (!start.add(minutely.step).isAfter(nowUtc)) continue;
      if (!start.isBefore(horizon)) break;
      if (minutely.precipitation[i] > _heavyRainMmPerHour) hasHeavyRain = true;
    }
    final hasIce = [
      current.weatherCode,
      if (hourly != null)
        for (final (i, start) in hourly.times.indexed)
          if (start.isBefore(horizon) &&
              start.add(const Duration(hours: 1)).isAfter(nowUtc))
            hourly.weatherCodes[i],
    ].any((c) => PrecipitationType.ofCode(c) == PrecipitationType.ice);
    if (hasIce) return const WeatherAlert(kind: WeatherAlertKind.ice);
    if (hasHeavyRain) {
      return const WeatherAlert(kind: WeatherAlertKind.heavyRain);
    }

    if (current.temperature > _heatAdvisoryC) {
      return const WeatherAlert(kind: WeatherAlertKind.heat);
    }

    return null;
  }
}
