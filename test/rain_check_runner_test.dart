import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_weather/domain/models/radar_frame.dart';
import 'package:flutter_weather/domain/models/weather_models.dart';
import 'package:flutter_weather/domain/repositories/weather_repository.dart';
import 'package:flutter_weather/l10n/l10n.dart';
import 'package:flutter_weather/providers/radar_provider.dart';
import 'package:flutter_weather/services/rain_check_runner.dart';
import 'package:flutter_weather/services/rain_forecast_analyzer.dart';
import 'package:flutter_weather/utils/result.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'support/fakes.dart';

class _FakeWeatherProvider implements WeatherRepository {
  _FakeWeatherProvider({this.minutelyResult});

  Result<MinutelyForecast>? minutelyResult;

  double? lastLat;
  double? lastLon;
  int? lastForecastSteps;
  bool? lastUseCache;

  @override
  Stream<Result<WeatherData>> fetchWeather({
    required double lat,
    required double lon,
    DateTime? endTime,
    bool forceRefresh = false,
  }) async* {
    yield Result.err(Exception('Not implemented'));
  }

  @override
  Future<Result<MinutelyForecast>> fetchMinutelyForecast({
    required double lat,
    required double lon,
    int forecastSteps = 8,
    bool useCache = true,
  }) async {
    lastLat = lat;
    lastLon = lon;
    lastForecastSteps = forecastSteps;
    lastUseCache = useCache;
    return minutelyResult ?? Result.err(Exception('No minutely result configured'));
  }
}

/// KNMI's radar for the coming hour in 5-minute steps, or no radar at all.
class _FakeRadar extends FakeRadarProvider {
  _FakeRadar([this.mmPerHour]);
  final List<double>? mmPerHour;

  @override
  Future<Result<MinutelyForecast?>> fetchPrecipitationSeries({
    required double lat,
    required double lon,
    required List<RadarFrame> frames,
    bool forceRefresh = false,
  }) async => Result.ok(
    mmPerHour == null
        ? null
        : MinutelyForecast(
            times: [for (final f in frames) f.time],
            precipitation: mmPerHour!,
            isRadar: true,
          ),
  );
}

Future<RainForecast?> _check({
  required WeatherRepository weatherProvider,
  RadarProvider? radarProvider,
  DateTime? nowUtcOverride,
  bool isShown = true,
}) async {
  final forecast = await RainCheckRunner.check(
    weatherProvider: weatherProvider,
    radarProvider: radarProvider ?? _FakeRadar(),
    nowUtcOverride: nowUtcOverride,
  );
  if (forecast != null && isShown) await RainCheckRunner.markNotified(forecast);
  return forecast;
}

void main() {
  setUpAll(initializeDateFormatting);

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  test('returns null when no location is saved', () async {
    final fakeProvider = _FakeWeatherProvider();
    final result = await _check(weatherProvider: fakeProvider);

    expect(result, isNull);
    expect(fakeProvider.lastLat, isNull);
  });

  test('checks nothing after the user turned alerts off', () async {
    await RainCheckRunner.saveLocation(52.3676, 4.9041, name: 'Amsterdam');
    await RainCheckRunner.setAlertsEnabled(false);
    final fakeProvider = _FakeWeatherProvider();
    expect(await _check(weatherProvider: fakeProvider), isNull);
    expect(fakeProvider.lastLat, isNull);
  });

  test('fails without any answer, so that the system tries again', () async {
    await RainCheckRunner.saveLocation(52.3676, 4.9041);
    final fakeProvider = _FakeWeatherProvider(
      minutelyResult: Result.err(Exception('Network error')),
    );

    await expectLater(
      _check(weatherProvider: fakeProvider),
      throwsA(isA<RainCheckFailed>()),
    );
    expect(await RainCheckRunner.lastChecked(), isNull);
    expect(fakeProvider.lastLat, 52.3676);
    expect(fakeProvider.lastLon, 4.9041);
    expect(fakeProvider.lastUseCache, isFalse);
  });

  test('returns forecast and dedupes on subsequent check for same event', () async {
    await RainCheckRunner.saveLocation(52.3676, 4.9041, name: 'Amsterdam');

    final now = DateTime.utc(2024, 6, 1, 12);
    final rainStart = now.add(const Duration(minutes: 10));

    final fakeProvider = _FakeWeatherProvider(
      minutelyResult: Result.ok(
        MinutelyForecast(
          times: [
            for (var i = 0; i < 5; i++) now.add(Duration(minutes: i * 10)),
          ],
          precipitation: const [0.0, 1.5, 2.0, 2.0, 0.0],
        ),
      ),
    );

    // First check finds imminent rain and notifies
    final firstResult = await _check(
      weatherProvider: fakeProvider,
      nowUtcOverride: now,
    );

    expect(firstResult, isNotNull);
    expect(firstResult!.startUtc, rainStart);
    expect(firstResult.duration, const Duration(minutes: 30));

    expect(
      rainNotificationTitle(
        lookupAppLocalizations(const Locale('en')),
        firstResult,
        alwaysUse24Hour: true,
      ),
      'Amsterdam: Light rain from '
      '${DateFormat.Hm().format(rainStart.toLocal())}',
    );

    // Second check within same event is deduped
    final secondResult = await _check(
      weatherProvider: fakeProvider,
      nowUtcOverride: now.add(const Duration(minutes: 2)),
    );

    expect(secondResult, isNull);
  });

  test('no alerts at night when the user wants none', () async {
    await RainCheckRunner.saveLocation(52, 5);
    await RainCheckRunner.setQuietAtNight(true);
    Future<RainForecast?> checkAt(int hour) {
      final now = DateTime(2024, 6, 1, hour).toUtc();
      return _check(
        weatherProvider: _FakeWeatherProvider(
          minutelyResult: Result.ok(
            MinutelyForecast(
              times: [
                for (var i = 0; i < 4; i++) now.add(Duration(minutes: 15 * i)),
              ],
              precipitation: const [0, 2, 2, 0],
            ),
          ),
        ),
        nowUtcOverride: now,
      );
    }

    expect(await checkAt(3), isNull);
    expect(await checkAt(22), isNull);
    expect(await checkAt(7), isNotNull);
  });

  test('a shower whose start moves a little is not announced twice', () async {
    await RainCheckRunner.saveLocation(52, 5);
    final now = DateTime.utc(2024, 6, 1, 12);
    Future<RainForecast?> checkWithRainAt(
      int minutes, {
      int after = 0,
      double rain = 1.5,
    }) {
      final checkedAt = now.add(Duration(minutes: after));
      final start = now.add(Duration(minutes: minutes));
      return _check(
        nowUtcOverride: checkedAt,
        weatherProvider: _FakeWeatherProvider(
          minutelyResult: Result.ok(
            MinutelyForecast(
              times: [checkedAt, start, start.add(const Duration(minutes: 15))],
              precipitation: [0, rain, 0],
            ),
          ),
        ),
      );
    }

    expect(await checkWithRainAt(15), isNotNull);
    expect(await checkWithRainAt(30, after: 10), isNull);
    // Heavier than the user was told is news, but only once.
    expect(await checkWithRainAt(30, after: 12, rain: 15), isNotNull);
    expect(await checkWithRainAt(30, after: 14, rain: 15), isNull);
    expect(await checkWithRainAt(30, after: 16), isNull);
    expect(await checkWithRainAt(200, after: 180), isNotNull);
  });

  group('with KNMI radar', () {
    final now = DateTime.utc(2024, 6, 1, 12);
    _FakeWeatherProvider model(List<double> rain, {List<int> codes = const []}) =>
        _FakeWeatherProvider(
          minutelyResult: Result.ok(
            MinutelyForecast(
              times: [
                for (var i = 0; i < rain.length; i++)
                  now.add(Duration(minutes: i * 15)),
              ],
              precipitation: rain,
              types: [for (final c in codes) PrecipitationType.ofCode(c)],
            ),
          ),
        );
    List<double> radarRain(int from, int to) => [
      // Steps of 5 minutes, the first one before now.
      for (var i = -1; i < 13; i++) i >= from && i < to ? 2.0 : 0.0,
    ];

    test('the radar decides, not the model', () async {
      await RainCheckRunner.saveLocation(52, 5);
      expect(
        await _check(
          weatherProvider: model([0, 5, 5, 0]),
          radarProvider: _FakeRadar(radarRain(0, 0)),
          nowUtcOverride: now,
        ),
        isNull,
      );
      final shower = await _check(
        weatherProvider: model([0, 0, 0, 0]),
        radarProvider: _FakeRadar(radarRain(4, 7)),
        nowUtcOverride: now,
      );
      expect(shower?.untilStart, const Duration(minutes: 20));
      expect(shower?.duration, const Duration(minutes: 15));
    });

    test('each shower gets its own alert, once it was shown', () async {
      await RainCheckRunner.saveLocation(52, 5);
      // Rain 12:10-12:15 and again from 12:35.
      Future<RainForecast?> checkAt(int minute, {bool isShown = true}) {
        final rain = [
          for (var i = minute ~/ 5 - 1; i < minute ~/ 5 + 13; i++)
            i == 2 || i >= 7 ? 2.0 : 0.0,
        ];
        return _check(
          weatherProvider: _FakeWeatherProvider(),
          radarProvider: _FakeRadar(rain),
          nowUtcOverride: now.add(Duration(minutes: minute)),
          isShown: isShown,
        );
      }

      expect(await checkAt(0, isShown: false), isNotNull);
      expect(await checkAt(0), isNotNull, reason: 'it was not shown yet');
      expect(await checkAt(5), isNull);
      expect(
        (await checkAt(15))?.startUtc,
        now.add(const Duration(minutes: 35)),
      );
      expect(await checkAt(20), isNull);
      // Elsewhere it is other rain.
      await RainCheckRunner.saveLocation(53, 6);
      expect(await checkAt(20), isNotNull);
    });

    test('the model adds snow, and the rain after the hour', () async {
      await RainCheckRunner.saveLocation(52, 5);
      final snow = await _check(
        weatherProvider: model(
          [0, 1, 1, 1, 1, 1, 0, 0],
          codes: [3, 73, 73, 73, 73, 73, 3, 3],
        ),
        radarProvider: _FakeRadar(radarRain(3, 13)),
        nowUtcOverride: now,
      );
      expect(snow?.type, PrecipitationType.snow);
      expect(snow?.duration, const Duration(minutes: 75));
    });

    test('without an answer from KNMI the model decides', () async {
      await RainCheckRunner.saveLocation(52, 5);
      expect(
        await _check(
          weatherProvider: model([0, 5, 5, 0]),
          nowUtcOverride: now,
        ),
        isNotNull,
      );
    });
  });

  test('a radar series the caller has is not asked for again', () async {
    await RainCheckRunner.saveLocation(52.09, 5.12);
    final now = DateTime.utc(2026, 12, 23, 12);
    final forecast = await RainCheckRunner.check(
      weatherProvider: _FakeWeatherProvider(),
      radarProvider: _FakeRadar(List.filled(14, 0)),
      radar: MinutelyForecast(
        times: [
          for (var i = 0; i < 12; i++) now.add(Duration(minutes: i * 5)),
        ],
        precipitation: [0, 0, 3, 3, 0, 0, 0, 0, 0, 0, 0, 0],
        isRadar: true,
      ),
      nowUtcOverride: now,
    );
    expect(forecast?.startUtc, now.add(const Duration(minutes: 10)));
  });

  test('no alerts for someone who was only offered them', () async {
    // The check can still run then, for the home screen widget.
    expect(await RainCheckRunner.wantsAlerts(), isTrue, reason: 'before 1.13');
    await RainCheckRunner.setAlertsOffered();
    expect(await RainCheckRunner.wantsAlerts(), isFalse);

    await RainCheckRunner.saveLocation(52.09, 5.12);
    final weather = _FakeWeatherProvider();
    expect(await _check(weatherProvider: weather), isNull);
    expect(weather.lastLat, isNull);

    await RainCheckRunner.setAlertsEnabled(true);
    expect(await RainCheckRunner.wantsAlerts(), isTrue);
  });
}
