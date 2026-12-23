import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_weather/domain/models/rain_outlook.dart';
import 'package:flutter_weather/domain/models/weather_models.dart';
import 'package:flutter_weather/services/rain_forecast_analyzer.dart';
import 'package:flutter_weather/utils/rain_intensity_scale.dart';

final _start = DateTime.utc(2026, 12, 23, 9);
DateTime _at(int minutes) => _start.add(Duration(minutes: minutes));

/// A series in 5-minute steps from 09:00.
MinutelyForecast _series(List<double> mmPerHour) => MinutelyForecast(
      times: [for (var i = 0; i < mmPerHour.length; i++) _at(i * 5)],
      precipitation: mmPerHour,
    );

void main() {
  test('dry until the end of the series', () {
    final outlook = RainOutlook.from(_series([0, 0, 0, 0.05]), _start);
    expect(outlook.kind, RainOutlookKind.dry);
    expect(outlook.horizon, _at(20));
  });

  test('rain later, with its start, end and heaviest intensity', () {
    final outlook = RainOutlook.from(_series([0, 0, 1, 4, 0, 0, 0]), _start);
    expect(outlook.kind, RainOutlookKind.rainLater);
    expect(outlook.start, _at(10));
    expect(outlook.end, _at(20));
    expect(outlook.intensity, RainIntensity.moderate);
  });

  test('rain now that lasts to the end has no end', () {
    final outlook = RainOutlook.from(_series([1, 1, 1]), _at(2));
    expect(outlook.kind, RainOutlookKind.rainNow);
    expect(outlook.end, isNull);
    expect(outlook.horizon, _at(15));
  });

  test('a short break does not end the rain, a long one does', () {
    expect(
      RainOutlook.from(_series([1, 0, 0, 1, 0, 0, 0]), _start).end,
      _at(20),
    );
    expect(
      RainOutlook.from(_series([1, 0, 0, 0, 1, 0, 0]), _start).end,
      _at(5),
    );
  });

  test('names the shower after a dry spell, with its heaviest rain', () {
    // Light until 09:10, dry until 09:30, then up to heavy.
    final outlook = RainOutlook.from(
      _series([1, 1, 0, 0, 0, 0, 1, 12, 0]),
      _start,
    );
    expect(outlook.end, _at(10));
    expect(outlook.next, (
      start: _at(30),
      end: _at(40),
      intensity: RainIntensity.heavy,
    ));
    expect(RainOutlook.from(_series([1, 0, 0, 0]), _start).next, isNull);
  });

  test('a short dip does not end the second shower either', () {
    final next = RainOutlook.from(
      _series([0, 1, 0, 0, 0, 0, 0.6, 0.3, 12, 12, 0, 0]),
      _start,
    ).next!;
    expect(next.intensity, RainIntensity.heavy);
    expect(next.end, _at(50));

    final toHorizon = RainOutlook.from(
      _series([1, 0, 0, 0, 1, 1]),
      _start,
    ).next!;
    expect(toHorizon.end, isNull, reason: 'it may go on');
  });

  test('"now" is how hard it rains now, with the peak apart', () {
    final outlook = RainOutlook.from(_series([1, 1, 3, 4, 0, 0, 0]), _start);
    expect(outlook.intensityNow, RainIntensity.light);
    expect(outlook.intensity, RainIntensity.moderate);
    expect(outlook.peakAt, _at(10));
    final later = RainOutlook.from(_series([0, 1, 3, 0, 0, 0]), _start);
    expect(later.intensityNow, isNull);
  });

  test('what shows as 0.4 mm/h is rain', () {
    RainOutlookKind kindOf(double mm) =>
        RainOutlook.from(_series([mm, 0, 0]), _start).kind;
    expect(kindOf(0.37), RainOutlookKind.rainNow);
    expect(kindOf(0.33), RainOutlookKind.drops);
  });

  test('rain that is over does not count', () {
    final outlook = RainOutlook.from(_series([9, 9, 0, 0, 0]), _at(12));
    expect(outlook.kind, RainOutlookKind.dry);
  });

  test('an expired, future-only or empty series is unknown, never dry', () {
    for (final (series, now) in [
      (_series([0, 0, 0]), _at(15)),
      (_series([0, 0, 0]), _at(-60)),
      (_series([]), _start),
    ]) {
      expect(RainOutlook.from(series, now).kind, RainOutlookKind.unknown);
    }
  });

  test('nextLikelyRain finds the first hour with a real chance', () {
    final hourly = HourlyForecast(
      times: [for (var h = 0; h < 30; h++) _start.add(Duration(hours: h))],
      temperatures: List.filled(30, 5),
      weatherCodes: List.filled(30, 3),
      rainChances: [90, 10, null, 45, 80],
    );
    final next = nextLikelyRain(hourly, afterUtc: _at(60));
    expect(next?.time, _start.add(const Duration(hours: 4)));
    expect(next?.chance, 80, reason: 'likely rain before a small chance');
    final possible = nextLikelyRain(
      HourlyForecast(
        times: hourly.times,
        temperatures: hourly.temperatures,
        weatherCodes: hourly.weatherCodes,
        rainChances: [90, 10, null, 45, 30],
      ),
      afterUtc: _at(60),
    );
    expect(possible?.chance, 45);
    expect(littleRainChance, 20, reason: '"little chance" is below 20%');
    expect(
      nextLikelyRain(hourly, afterUtc: _start.add(const Duration(hours: 5))),
      isNull,
    );
  });

  test('hourly rain chances move to the hour they are about', () {
    // Open-Meteo: 70 at 11:00 is the chance between 10:00 and 11:00.
    final hourly = HourlyForecast.fromJson({
      'time': ['2026-12-23T10:00', '2026-12-23T11:00'],
      'temperature_2m': [5, 5],
      'weather_code': [3, 61],
      'precipitation_probability': [0, 70],
      'is_day': [1, 0],
    });
    expect(hourly.rainChanceAt(0), 70);
    expect(hourly.rainChanceAt(1), isNull);
    expect(hourly.weatherCodes, [61, 61], reason: 'the icon moves along');
    expect(hourly.isDayAt(1), isFalse);
  });

  test('less than light rain is a few drops, not rain and not dry', () {
    final outlook = RainOutlook.from(_series([0, 0, 0.12, 0.3]), _start);
    expect(outlook.kind, RainOutlookKind.drops);
    expect(outlook.start, _at(10));
    // The alerts agree.
    expect(
      RainForecastAnalyzer.analyze(
        minutely: _series([0, 0, 0.12, 0.3]),
        nowUtc: _start,
      ),
      isNull,
    );
  });

  test('drops around the rain are not called dry', () {
    // As on 23 December 2026: drizzle, a light shower, drizzle again.
    final outlook = RainOutlook.from(_series([0.1, 0.1, 0.1, 1, 0.1, 0.2, 0.1]), _start);
    expect(outlook.kind, RainOutlookKind.rainLater);
    expect(outlook.end, _at(20));
    expect(outlook.dropsStart, _start);
    expect(outlook.hasDropsAfter, isTrue);

    // One step of drops after the rain is part of it.
    final tail = RainOutlook.from(_series([0, 1, 0.2, 0, 0]), _start);
    expect(tail.end, _at(15));
    expect(tail.hasDropsAfter, isFalse);

    // Mostly dry between two showers.
    expect(
      RainOutlook.from(
        _series([0, 1, 0, 0, 0, 0.2, 1]),
        _start,
      ).hasDropsAfter,
      isFalse,
    );

    // Drops after the next shower do not make the break before it wet.
    final dry = RainOutlook.from(
      _series([0, 1, 0, 0, 0, 0, 1, 0.2]),
      _start,
    );
    expect(dry.next?.start, _at(30));
    expect(dry.dropsStart, isNull);
    expect(dry.hasDropsAfter, isFalse);
  });

  test('nextLikelyRain counts the hour that already started', () {
    final hourly = HourlyForecast(
      times: [_start, _start.add(const Duration(hours: 1))],
      temperatures: [5, 5],
      weatherCodes: [61, 3],
      rainChances: [60, 0],
    );
    expect(
      nextLikelyRain(hourly, afterUtc: _at(25)),
      (time: _at(25), chance: 60),
    );
  });
}
