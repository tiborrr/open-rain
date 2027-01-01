import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_weather/domain/models/radar_fusion.dart';
import 'package:flutter_weather/domain/models/weather_models.dart';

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
    expect(codeNow(51, 0.2), 51);
    expect(codeNow(51, 1), 61, reason: 'more than drizzle');
  });

  test('"Currently" says no rain when the radar sees none', () {
    expect(codeNow(61, 0), 3);
    expect(codeNow(1, 0), 1);
  });

  test('rain only the radar sees is snow when it freezes', () {
    final now = DateTime.now().toUtc();
    final cold = fakeWeather(temperature: -2).copyWith(
      minutely: MinutelyForecast(
        times: [now, now.add(const Duration(minutes: 5))],
        precipitation: [1, 1],
        isRadar: true,
      ),
    );
    expect(cold.codeNow(now), 71);
    expect(cold.typeAt(now), PrecipitationType.snow);

    // The model can have freezing rain just after the radar sees the first.
    cold.hourly.weatherCodes[1] = 66;
    expect(cold.codeNow(now), 66);
    expect(cold.typeAt(now), PrecipitationType.ice);
    expect(cold.hourlyFrom(now).weatherCodes.first, 66);

    // Snow that turns into freezing rain is still snow in its own hour.
    cold.hourly.weatherCodes[0] = 71;
    expect(cold.codeNow(now), 71);
    expect(cold.typeAt(now), PrecipitationType.snow);
  });

  test('the model keeps what the radar cannot tell', () {
    expect(codeNow(73, 1), 73, reason: 'snow');
    expect(codeNow(95, 0), 95, reason: 'thunderstorm');
    expect(codeNow(3, 5, isRadar: false), 3);
  });

  test('a large chance of rain is not a plain cloud', () {
    final now = DateTime.now().toUtc();
    final hour = DateTime.utc(now.year, now.month, now.day, now.hour);
    final hourly = fakeWeather()
        .copyWith(
          hourly: HourlyForecast(
            times: [for (var i = 6; i < 9; i++) hour.add(Duration(hours: i))],
            temperatures: [8, 8, -3],
            weatherCodes: [3, 3, 3],
            rainChances: [45, 90, 90],
          ),
        )
        .hourlyFrom(now);
    expect(hourly.weatherCodes, [3, 51, 71]);
  });

  group('the forecast agrees with the headline', () {
    // 12:30 on a day with hours of weather codes, chances and mm.
    final now = DateTime.utc(2026, 12, 23, 12, 30);
    final midnight = DateTime.utc(2026, 12, 23);

    WeatherData weather({
      required Map<int, (int code, int chance, double mm)> hours,
      List<double>? radar,
    }) => fakeWeather().copyWith(
      hourly: HourlyForecast(
        times: [for (var h = 0; h < 48; h++) midnight.add(Duration(hours: h))],
        temperatures: List.filled(48, 5),
        weatherCodes: [for (var h = 0; h < 48; h++) hours[h]?.$1 ?? 3],
        rainChances: [for (var h = 0; h < 48; h++) hours[h]?.$2 ?? 0],
        precipitation: [for (var h = 0; h < 48; h++) hours[h]?.$3 ?? 0],
      ),
      daily: DailyForecast(
        times: [midnight, midnight.add(const Duration(days: 1))],
        maxTemps: [9, 9],
        minTemps: [3, 3],
        weatherCodes: [65, 61],
        precipitationSums: [12, 2],
        rainChances: [90, 40],
      ),
      minutely: MinutelyForecast(
        times: [
          for (var i = 0; i < 24; i++) now.add(Duration(minutes: 5 * i)),
        ],
        precipitation: radar ?? List.filled(24, 0),
        isRadar: radar != null,
      ),
    );

    test('hours the radar covers follow the radar', () {
      final hourly = weather(
        hours: {12: (61, 60, 1), 14: (61, 60, 1), 15: (61, 60, 1)},
        // Dry until 13:30, then rain; the radar ends at 14:30.
        radar: [for (var i = 0; i < 24; i++) i < 12 ? 0.0 : 3.0],
      ).hourlyFrom(now);
      expect((hourly.weatherCodes[12], hourly.rainChanceAt(12)), (3, 0));
      expect((hourly.weatherCodes[13], hourly.rainChanceAt(13)), (63, 100));
      // The radar ends at 14:30, in the rain.
      expect((hourly.weatherCodes[14], hourly.rainChanceAt(14)), (61, 100));
      expect((hourly.weatherCodes[15], hourly.rainChanceAt(15)), (61, 60));
    });

    test('rain with a small chance gets no rain icon, ice does', () {
      final hourly = weather(
        hours: {14: (61, 8, 0.1), 15: (66, 8, 0.1), 16: (61, 30, 0.1)},
      ).hourlyFrom(now);
      expect(hourly.weatherCodes.sublist(14, 17), [3, 66, 61]);
    });

    test('drizzle on the chart keeps its icon, whatever the chance', () {
      final data = weather(hours: {12: (51, 5, 0.1)});
      final drizzle = data.copyWith(
        minutely: MinutelyForecast(
          times: data.minutely.times,
          precipitation: List.filled(24, 0.12),
        ),
      );
      expect(drizzle.hourlyFrom(now).weatherCodes[12], 51);
    });

    test('a dry end of the radar leaves the rest of the hour to the model', () {
      final hourly = weather(
        hours: {14: (61, 60, 1)},
        radar: List.filled(24, 0),
      ).hourlyFrom(now);
      expect((hourly.weatherCodes[14], hourly.rainChanceAt(14)), (61, 60));
    });

    test('rain on the radar today is certain', () {
      final daily = weather(
        hours: {12: (3, 10, 0)},
        radar: [for (var i = 0; i < 24; i++) i < 6 ? 3.0 : 0.0],
      ).dailyFrom(now);
      expect(daily.rainChances, [100, 40]);
      expect(daily.precipitationSums.first, closeTo(1.5, 0.01));
    });

    test('drops on the radar keep the chance of real rain', () {
      final data = weather(
        hours: {12: (3, 10, 0), 18: (61, 25, 1)},
        radar: List.filled(24, 0.12),
      );
      expect(data.hourlyFrom(now).rainChanceAt(12), 10);
      expect(data.dailyFrom(now).rainChances.first, 25);
    });

    test('today is about the rest of the day', () {
      final daily = weather(
        hours: {8: (65, 90, 11), 18: (61, 25, 1)},
      ).dailyFrom(now);
      expect(daily.weatherCodes, [61, 3], reason: 'tomorrow has no wet hour');
      expect(daily.rainChances, [25, 40]);
      expect(daily.precipitationSums, [1, 2]);
    });
  });

  test('a day is split in parts that agree with it', () {
    // 13:30 at a place in UTC+1.
    const offset = Duration(hours: 1);
    final midnight = DateTime.utc(2026, 1, 12).subtract(offset);
    final now = midnight.add(const Duration(hours: 13, minutes: 30));
    final codes = {8: 65, 20: 61, 25: 61, 31: 61, 33: 71, 47: 80};
    final daily = WeatherData(
      current: fakeWeather().current,
      minutely: MinutelyForecast(times: [], precipitation: []),
      hourly: HourlyForecast(
        times: [for (var h = 0; h < 48; h++) midnight.add(Duration(hours: h))],
        temperatures: [for (var h = 0; h < 48; h++) h.toDouble()],
        feelsLike: [for (var h = 0; h < 47; h++) h - 3.0],
        weatherCodes: [for (var h = 0; h < 48; h++) codes[h] ?? 2],
        // The rain of the first night is too unlikely to show.
        rainChances: [
          for (var h = 0; h < 48; h++)
            h == 25 ? 10 : (codes.containsKey(h) ? 60 : 5),
        ],
        daylight: [for (var h = 0; h < 48; h++) h % 24 >= 9 && h % 24 < 17],
      ),
      daily: DailyForecast(
        times: [midnight, midnight.add(const Duration(days: 1))],
        maxTemps: const [3, 3],
        minTemps: const [-1, -1],
        weatherCodes: const [65, 80],
      ),
      timezone: 'Europe/Amsterdam',
      utcOffset: offset,
    ).dailyFrom(now);

    final today = daily.partsAt(0);
    expect(today.map((p) => p.name), [
      DayPartName.afternoon,
      DayPartName.evening,
    ], reason: 'the rest is over');
    expect(today.map((p) => p.weatherCode), [2, 61]);
    expect(today.first.temperature, 15, reason: '13:00 to 18:00');
    expect(today.first.feelsLike, 12);

    final tomorrow = daily.partsAt(1);
    expect(tomorrow.map((p) => p.name), DayPartName.values);
    expect(tomorrow.map((p) => p.weatherCode), [3, 71, 2, 80]);
    expect(tomorrow.map((p) => p.rainChance), [10, 60, 5, 60]);
    expect(tomorrow.map((p) => p.isDay), [false, true, true, false]);
    expect(tomorrow[1].rainAndSnow, (61, 71));
    expect(tomorrow.last.feelsLike, isNull, reason: 'an hour is unknown');
  });

  test('a day knows its rain and its snow, in the order they come', () {
    final midnight = DateTime.utc(2026, 1, 12);
    DailyForecast daily(Map<int, int> codes, {int hour = 0}) => WeatherData(
      current: fakeWeather().current,
      minutely: MinutelyForecast(times: [], precipitation: []),
      hourly: HourlyForecast(
        times: [for (var h = 0; h < 48; h++) midnight.add(Duration(hours: h))],
        temperatures: List.filled(48, 1),
        weatherCodes: [for (var h = 0; h < 48; h++) codes[h] ?? 3],
      ),
      daily: DailyForecast(
        times: [midnight, midnight.add(const Duration(days: 1))],
        maxTemps: const [3, 3],
        minTemps: const [-1, -1],
        weatherCodes: const [73, 73],
      ),
      timezone: 'UTC',
      utcOffset: Duration.zero,
    ).dailyFrom(midnight.add(Duration(hours: hour)));

    final mixed = {8: 61, 9: 63, 15: 71, 16: 73, 30: 75, 40: 61};
    expect(daily(mixed).rainAndSnowAt(0), (63, 73));
    expect(daily(mixed).rainAndSnowAt(1), (75, 61));
    expect(
      daily(mixed, hour: 12).rainAndSnowAt(0),
      isNull,
      reason: 'the rain of this morning is over',
    );
    expect(daily({8: 63}).rainAndSnowAt(0), isNull);
    expect(daily({8: 71}).rainAndSnowAt(0), isNull);
  });
}
