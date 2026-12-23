import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_weather/models/weather_models.dart';

import 'support/fakes.dart';

void main() {
  /// The code on screen when the model says [code] and it rains [mmPerHour].
  int codeNow(int code, double mmPerHour, {bool isRadar = true}) {
    final weather = fakeWeather();
    final now = DateTime.now().toUtc();
    return weather
        .copyWith(
          current: CurrentWeather(
            temperature: 8,
            humidity: 80,
            precipitation: 0,
            weatherCode: code,
            windGust: 30,
            lat: 52,
            lon: 5,
          ),
          minutely: MinutelyForecast(
            times: [now, now.add(const Duration(minutes: 5))],
            precipitation: [mmPerHour, 0],
            isRadar: isRadar,
          ),
        )
        .codeNow(now.add(const Duration(minutes: 1)));
  }

  test('"Currently" says rain when the radar sees rain', () {
    expect(codeNow(3, 0.2), 51);
    expect(codeNow(3, 1), 61);
    expect(codeNow(0, 4), 63);
    expect(codeNow(3, 20), 65);
  });

  test('"Currently" says no rain when the radar sees none', () {
    expect(codeNow(61, 0), 3);
    expect(codeNow(1, 0), 1);
  });

  test('the model keeps what the radar cannot tell', () {
    expect(codeNow(73, 1), 73, reason: 'snow');
    expect(codeNow(95, 0), 95, reason: 'thunderstorm');
    expect(codeNow(3, 5, isRadar: false), 3);
  });
}
