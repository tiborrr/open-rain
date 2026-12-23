import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_weather/models/weather_models.dart';
import 'package:flutter_weather/services/knmi_gfi.dart';

void main() {
  test('Open-Meteo minutely_15 sums become mm/h', () {
    // Open-Meteo's minutely_15 precipitation is the mm that fell in the
    // preceding 15 minutes: 0.625 mm in 15 min is 2.5 mm/h (Moderate).
    final forecast = MinutelyForecast.fromJson({
      'time': ['2026-04-20T12:00', '2026-04-20T12:15', '2026-04-20T12:30'],
      'precipitation': [0, 0.1, 0.625],
    });
    expect(forecast.precipitation, [0.0, 0.4, 2.5]);
    // Open-Meteo stamps the end of each 15 minutes; the model keeps the start,
    // or rain would seem to begin 15 minutes late.
    expect(forecast.times.last, DateTime.utc(2026, 4, 20, 12, 15));
    expect(forecast.step, const Duration(minutes: 15));
  });

  test('KNMI nowcast values stay mm/h', () {
    // KNMI's WMS already serves precipitation_nowcast in mm/h.
    final forecast = KnmiGfi.parseSeries([
      {
        'data': {'2026-04-20T12:00:00Z': '2.500000'},
      },
    ]);
    expect(forecast!.precipitation, [2.5]);
  });
}
