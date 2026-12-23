import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_weather/domain/models/weather_models.dart';
import 'package:flutter_weather/services/weather_alert_analyzer.dart';

import 'support/fakes.dart';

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

    test('old weather gives no warning for now', () {
      WeatherAlertKind? kindAfter(Duration age) => WeatherAlertAnalyzer.analyze(
        nowUtc: DateTime.utc(2024, 7, 1, 12),
        current: _current(temp: 38),
        currentAt: DateTime.utc(2024, 7, 1, 12).subtract(age),
        minutely: MinutelyForecast(times: const [], precipitation: const []),
      )?.kind;
      expect(kindAfter(const Duration(minutes: 20)), WeatherAlertKind.heat);
      expect(kindAfter(const Duration(hours: 5)), isNull);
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

  test('warns for freezing rain in the next 2 hours only', () {
    final now = DateTime.utc(2026, 1, 5, 8, 30);
    WeatherAlert? alertWithIceAt(int hour) => WeatherAlertAnalyzer.analyze(
      current: fakeWeather().current,
      minutely: MinutelyForecast(times: const [], precipitation: const []),
      hourly: HourlyForecast(
        times: [for (var h = 0; h < 24; h++) DateTime.utc(2026, 1, 5, h)],
        temperatures: List.filled(24, -1),
        weatherCodes: [for (var h = 0; h < 24; h++) h == hour ? 66 : 3],
      ),
      nowUtc: now,
    );
    expect(alertWithIceAt(7), isNull);
    expect(alertWithIceAt(8)?.kind, WeatherAlertKind.ice);
    expect(alertWithIceAt(10)?.kind, WeatherAlertKind.ice);
    expect(alertWithIceAt(11), isNull);
  });
}
