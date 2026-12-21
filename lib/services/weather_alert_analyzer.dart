import '../models/weather_models.dart';

/// Pure rules that turn parsed weather signals into a [WeatherAlert].
abstract final class WeatherAlertAnalyzer {
  WeatherAlertAnalyzer._();

  /// Heavy-rain intensity (mm/h) considered "danger": 5 mm in a 15-min slot.
  static const double _heavyRainMmPerHour = 20.0;

  /// Number of leading 15-min slots scanned for incoming heavy rain.
  static const int _lookaheadSlots = 8;

  /// Heat-advisory threshold in degrees Celsius.
  static const double _heatAdvisoryC = 35.0;

  /// Returns the highest-severity alert applicable, or `null` if none fires.
  static WeatherAlert? analyze({
    required CurrentWeather current,
    required MinutelyForecast minutely,
  }) {
    final upcoming = minutely.precipitation.take(_lookaheadSlots);
    final hasHeavyRain = upcoming.any((p) => p > _heavyRainMmPerHour);
    if (hasHeavyRain) {
      return const WeatherAlert(kind: WeatherAlertKind.heavyRain);
    }

    if (current.temperature > _heatAdvisoryC) {
      return const WeatherAlert(kind: WeatherAlertKind.heat);
    }

    return null;
  }
}
