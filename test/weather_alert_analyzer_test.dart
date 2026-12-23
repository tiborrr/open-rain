import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_weather/models/weather_models.dart';
import 'package:flutter_weather/services/weather_alert_analyzer.dart';

CurrentWeather _current({double temp = 20, double gust = 5}) => CurrentWeather(
      temperature: temp,
      humidity: 50,
      precipitation: 0,
      weatherCode: 1,
      windGust: gust,
      lat: 0,
      lon: 0,
    );

void main() {
  group('WeatherAlertAnalyzer', () {
    test('returns null when nothing is severe', () {
      final alert = WeatherAlertAnalyzer.analyze(
        nowUtc: DateTime.utc(2024),
        current: _current(),
        minutely: MinutelyForecast(
          times: [DateTime.utc(2024)],
          precipitation: const [0.1],
        ),
      );
      expect(alert, isNull);
    });

    // Precipitation is mm/h; heavy rain is above 20 mm/h (5 mm in 15 min).
    test('flags heavy rain in lookahead window', () {
      final alert = WeatherAlertAnalyzer.analyze(
        nowUtc: DateTime.utc(2024),
        current: _current(),
        minutely: MinutelyForecast(
          times: List.generate(8, (i) => DateTime.utc(2024, 1, 1, 0, 15 * i)),
          precipitation: const [0, 0, 24.0, 0, 0, 0, 0, 0],
        ),
      );
      expect(alert?.kind, WeatherAlertKind.heavyRain);
    });

    test('does not flag 19 mm/h', () {
      final alert = WeatherAlertAnalyzer.analyze(
        nowUtc: DateTime.utc(2024),
        current: _current(),
        minutely: MinutelyForecast(
          times: [DateTime.utc(2024)],
          precipitation: const [19.0],
        ),
      );
      expect(alert, isNull);
    });

    test('ignores heavy rain past the lookahead', () {
      final alert = WeatherAlertAnalyzer.analyze(
        nowUtc: DateTime.utc(2024),
        current: _current(),
        minutely: MinutelyForecast(
          times: List.generate(10, (i) => DateTime.utc(2024, 1, 1, 0, 15 * i)),
          precipitation: const [0, 0, 0, 0, 0, 0, 0, 0, 99, 99],
        ),
      );
      expect(alert, isNull);
    });

    test('flags heat advisory above threshold', () {
      final alert = WeatherAlertAnalyzer.analyze(
        nowUtc: DateTime.utc(2024),
        current: _current(temp: 36),
        minutely: MinutelyForecast(times: const [], precipitation: const []),
      );
      expect(alert?.kind, WeatherAlertKind.heat);
    });

    test('rain takes precedence over heat', () {
      final alert = WeatherAlertAnalyzer.analyze(
        nowUtc: DateTime.utc(2024),
        current: _current(temp: 40),
        minutely: MinutelyForecast(
          times: [DateTime.utc(2024)],
          precipitation: const [40.0],
        ),
      );
      expect(alert?.kind, WeatherAlertKind.heavyRain);
    });
  });
}
