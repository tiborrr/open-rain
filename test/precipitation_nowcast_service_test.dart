import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_weather/domain/models/precipitation_nowcast.dart';
import 'package:flutter_weather/domain/models/radar_frame.dart';
import 'package:flutter_weather/domain/models/radar_layer_config.dart';
import 'package:flutter_weather/domain/models/weather_models.dart';
import 'package:flutter_weather/domain/repositories/weather_repository.dart';
import 'package:flutter_weather/providers/radar_provider.dart';
import 'package:flutter_weather/services/precipitation_nowcast_service.dart';
import 'package:flutter_weather/utils/result.dart';

class _FakeRadarProvider extends RadarProvider {
  _FakeRadarProvider({
    this.frames = const [],
    this.centerForecast,
  });

  List<RadarFrame> frames;
  MinutelyForecast? centerForecast;

  @override
  void invalidateCaches() {}

  @override
  Future<Result<List<RadarFrame>>> fetchRadarFrames({
    double? lat,
    double? lon,
    bool forceRefresh = false,
  }) async {
    return Result.ok(frames);
  }

  @override
  Future<Result<MinutelyForecast?>> fetchPrecipitationSeries({
    required double lat,
    required double lon,
    required List<RadarFrame> frames,
    bool forceRefresh = false,
  }) async {
    if ((lat - 52.3676).abs() < 0.0001 && (lon - 4.9041).abs() < 0.0001) {
      return Result.ok(centerForecast);
    }
    return const Result.ok(null);
  }

  @override
  RadarLayerConfig getLayerConfig(RadarFrame frame) =>
      RadarLayerConfig.tiles('');
}

class _SlowRadarProvider extends _FakeRadarProvider {
  _SlowRadarProvider(this.answer, {super.frames, super.centerForecast});

  final Future<void> answer;

  @override
  Future<Result<List<RadarFrame>>> fetchRadarFrames({
    double? lat,
    double? lon,
    bool forceRefresh = false,
  }) async {
    await answer;
    return super.fetchRadarFrames(
      lat: lat,
      lon: lon,
      forceRefresh: forceRefresh,
    );
  }
}

class _FakeWeatherProvider implements WeatherRepository {
  _FakeWeatherProvider({required this.fallbackForecast});
  final MinutelyForecast fallbackForecast;

  @override
  Stream<Result<WeatherData>> fetchWeather({
    required double lat,
    required double lon,
    DateTime? endTime,
    bool forceRefresh = false,
  }) async* {
    yield Result.ok(
      WeatherData(
        current: CurrentWeather(
          temperature: 15,
          humidity: 60,
          precipitation: 0,
          weatherCode: 1,
          windGust: 5,
          lat: lat,
          lon: lon,
        ),
        hourly: HourlyForecast(times: [], temperatures: [], weatherCodes: []),
        minutely: fallbackForecast,
        daily: DailyForecast(
          times: [],
          maxTemps: [],
          minTemps: [],
          weatherCodes: [],
        ),
        utcOffset: Duration.zero,
        timezone: 'UTC',
      ),
    );
  }

  @override
  Future<Result<MinutelyForecast>> fetchMinutelyForecast({
    required double lat,
    required double lon,
    int forecastSteps = 8,
    bool useCache = true,
  }) async {
    return Result.ok(fallbackForecast);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final baseTime = DateTime.utc(2024, 4, 1, 12);

  final sampleFrames = [
    RadarFrame(frameId: 'f1', time: baseTime),
    RadarFrame(frameId: 'f2', time: baseTime.add(const Duration(minutes: 5))),
    RadarFrame(frameId: 'f3', time: baseTime.add(const Duration(minutes: 10))),
  ];

  MinutelyForecast makeForecast(List<double> values) {
    return MinutelyForecast(
      times: [
        baseTime,
        baseTime.add(const Duration(minutes: 5)),
        baseTime.add(const Duration(minutes: 10)),
      ],
      precipitation: values,
    );
  }

  final fallbackForecast = makeForecast([0.1, 0.2, 0.3]);
  final knmiForecast = makeForecast([1.0, 2.0, 3.0]);

  group('PrecipitationNowcastService', () {
    test('getNowcast does not wait for the radar to show the weather',
        () async {
      final radarAnswer = Completer<void>();
      final fakeProvider = _SlowRadarProvider(
        radarAnswer.future,
        frames: sampleFrames,
        centerForecast: knmiForecast,
      );
      final service = PrecipitationNowcastService(
        radarProvider: fakeProvider,
        weatherProvider: _FakeWeatherProvider(
          fallbackForecast: fallbackForecast,
        ),
      );

      final events = <PrecipitationNowcast>[];
      final sub = service
          .getNowcast(lat: 52.3676, lon: 4.9041)
          .listen(events.add);
      await pumpEventQueue();

      expect(events, hasLength(1));
      expect(events.single.centerForecast, equals(fallbackForecast));
      expect(events.single.frames, isEmpty);
      expect(events.single.isRadarLoading, isTrue);

      radarAnswer.complete();
      await pumpEventQueue();
      expect(
        events.last.centerForecast.precipitation,
        equals(knmiForecast.precipitation),
      );
      expect(events.last.centerForecast.isRadar, isTrue);
      // The chart uses every step, the map one per 10 minutes.
      expect(events.last.frames.map((f) => f.frameId), ['f1', 'f3']);
      expect(events.last.isRadarLoading, isFalse);
      await sub.cancel();
    });

    test('getNowcast clears isRadarLoading when radar returns empty frames',
        () async {
      final radarAnswer = Completer<void>();
      final fakeProvider = _SlowRadarProvider(
        radarAnswer.future,
      );
      final service = PrecipitationNowcastService(
        radarProvider: fakeProvider,
        weatherProvider: _FakeWeatherProvider(
          fallbackForecast: fallbackForecast,
        ),
      );

      final events = <PrecipitationNowcast>[];
      final sub = service
          .getNowcast(lat: 52.3676, lon: 4.9041)
          .listen(events.add);
      await pumpEventQueue();

      expect(events, hasLength(1));
      expect(events.single.isRadarLoading, isTrue);

      radarAnswer.complete();
      await pumpEventQueue();
      expect(events.last.isRadarLoading, isFalse);
      expect(events.last.frames, isEmpty);
      await sub.cancel();
    });

    test(
        'getNowcast falls back to fallback series when center series is null or unusable',
        () async {
      final fakeProvider = _FakeRadarProvider(
        frames: sampleFrames, // GFI failure (centerForecast defaults to null)
      );
      final weatherProvider = _FakeWeatherProvider(
        fallbackForecast: fallbackForecast,
      );

      final service = PrecipitationNowcastService(
        radarProvider: fakeProvider,
        weatherProvider: weatherProvider,
      );

      final events = await service
          .getNowcast(
            lat: 52.3676,
            lon: 4.9041,
          )
          .toList();

      // After KNMI answered without a usable series: still Open-Meteo's,
      // and the radar frames are there.
      expect(events.last.centerForecast, equals(fallbackForecast));
      // The chart uses every step, the map one per 10 minutes.
      expect(events.last.frames.map((f) => f.frameId), ['f1', 'f3']);
    });
  });
}
