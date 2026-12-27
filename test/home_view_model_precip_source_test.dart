import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_weather/domain/models/radar_frame.dart';
import 'package:flutter_weather/domain/models/radar_layer_config.dart';
import 'package:flutter_weather/domain/models/weather_models.dart';
import 'package:flutter_weather/domain/repositories/weather_repository.dart';
import 'package:flutter_weather/providers/location_provider.dart';
import 'package:flutter_weather/providers/radar_provider.dart';
import 'package:flutter_weather/services/precipitation_nowcast_service.dart';
import 'package:flutter_weather/utils/result.dart';
import 'package:flutter_weather/view_models/home_view_model.dart';

class _FixedLocationProvider implements LocationProvider {
  @override
  Future<bool> needsPermission() async => false;

  @override
  Future<ResolvedLocation> getCurrentLocation({bool askPermission = false}) async =>
      const ResolvedLocation(lat: 52.0, lon: 5.0, name: 'Test');

  @override
  Stream<ResolvedLocation> getSignificantLocationUpdates({
    double minDistanceMeters = 1000.0,
  }) =>
      const Stream.empty();

  @override
  Future<Result<List<LocationResult>>> searchLocations(String query) async =>
      const Result.ok([]);
}

class _OpenMeteoWithMinutely implements WeatherRepository {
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
          temperature: 10,
          humidity: 50,
          precipitation: 0,
          weatherCode: 1,
          windGust: 5,
          lat: lat,
          lon: lon,
        ),
        hourly: HourlyForecast(
          times: const [],
          temperatures: const [],
          weatherCodes: const [],
        ),
        minutely: MinutelyForecast(
          times: [
            DateTime.utc(2024, 4, 2, 12),
            DateTime.utc(2024, 4, 2, 12, 15),
          ],
          precipitation: const [0.25, 0.5],
        ),
        daily: DailyForecast(
          times: const [],
          maxTemps: const [],
          minTemps: const [],
          weatherCodes: const [],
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
    return Result.ok(
      MinutelyForecast(
        times: [
          DateTime.utc(2024, 4, 2, 12),
          DateTime.utc(2024, 4, 2, 12, 15),
        ],
        precipitation: const [0.25, 0.5],
      ),
    );
  }
}

class _KnmiStyleRadar extends RadarProvider {
  @override
  Future<Result<List<RadarFrame>>> fetchRadarFrames({
    double? lat,
    double? lon,
    bool forceRefresh = false,
  }) async => Result.ok([
    RadarFrame(
      frameId: '2024-04-02T12:00:00Z',
      time: DateTime.utc(2024, 4, 2, 12),
    ),
  ]);

  @override
  RadarLayerConfig getLayerConfig(RadarFrame frame) =>
      RadarLayerConfig.tiles('https://example/{z}/{x}/{y}.png');

  @override
  void invalidateCaches() {}

  @override
  Future<Result<MinutelyForecast?>> fetchPrecipitationSeries({
    required double lat,
    required double lon,
    required List<RadarFrame> frames,
    bool forceRefresh = false,
  }) async => Result.ok(
    MinutelyForecast(
      times: [DateTime.utc(2024, 4, 2, 12), DateTime.utc(2024, 4, 2, 13)],
      precipitation: const [99.0, 99.0],
    ),
  );
}

class _NoKnmiSeriesRadar extends _KnmiStyleRadar {
  @override
  Future<Result<MinutelyForecast?>> fetchPrecipitationSeries({
    required double lat,
    required double lon,
    required List<RadarFrame> frames,
    bool forceRefresh = false,
  }) async => const Result.ok(null);
}

class _DelayedRadar extends _KnmiStyleRadar {
  _DelayedRadar(this.gate);
  Completer<void> gate;

  @override
  Future<Result<List<RadarFrame>>> fetchRadarFrames({
    double? lat,
    double? lon,
    bool forceRefresh = false,
  }) async {
    await gate.future;
    return super.fetchRadarFrames(
      lat: lat,
      lon: lon,
      forceRefresh: forceRefresh,
    );
  }
}

class _DelayedLocationProvider extends _FixedLocationProvider {
  _DelayedLocationProvider(this.gate);
  final Completer<void> gate;

  @override
  Future<ResolvedLocation> getCurrentLocation({bool askPermission = false}) async {
    await gate.future;
    return super.getCurrentLocation();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'HomeViewModel uses KNMI GFI minutely for chart when available',
    () async {
      final vm = HomeViewModel(
        nowcastService: PrecipitationNowcastService(
          radarProvider: _KnmiStyleRadar(),
          weatherProvider: _OpenMeteoWithMinutely(),
        ),
        locationProvider: _FixedLocationProvider(),
      );

      await vm.loadDashboard.execute(
        const LocationSelection(lat: 52.0, lon: 5.0, name: 'Test'),
      );

      // The dashboard shows Open-Meteo's series first, then KNMI's.
      expect(vm.weatherData, isNotNull);
      await pumpEventQueue();
      expect(vm.weatherData!.minutely.precipitation, [99.0, 99.0]);
    },
  );

  test(
    'HomeViewModel falls back to Open-Meteo minutely when KNMI GFI is empty',
    () async {
      final vm = HomeViewModel(
        nowcastService: PrecipitationNowcastService(
          radarProvider: _NoKnmiSeriesRadar(),
          weatherProvider: _OpenMeteoWithMinutely(),
        ),
        locationProvider: _FixedLocationProvider(),
      );

      await vm.loadDashboard.execute(
        const LocationSelection(lat: 52.0, lon: 5.0, name: 'Test'),
      );

      expect(vm.weatherData, isNotNull);
      await pumpEventQueue();
      expect(vm.weatherData!.minutely.precipitation, [0.25, 0.5]);
    },
  );

  test(
    'HomeViewModel optimistically updates location name and clears stale data on setManualLocation',
    () async {
      final vm = HomeViewModel(
        nowcastService: PrecipitationNowcastService(
          radarProvider: _KnmiStyleRadar(),
          weatherProvider: _OpenMeteoWithMinutely(),
        ),
        locationProvider: _FixedLocationProvider(),
      );

      // Initial load
      await vm.loadDashboard.execute(
        const LocationSelection(lat: 52.0, lon: 5.0, name: 'Initial City'),
      );
      expect(vm.currentLocationName, 'Initial City');
      expect(vm.weatherData, isNotNull);

      // Set manual location to a new city: verify immediate optimistic change
      final future = vm.setManualLocation(35.0, 139.0, 'New City');
      expect(vm.currentLocationName, 'New City');
      expect(vm.weatherData, isNull);
      expect(vm.isInitialLoading, isTrue);

      await future;
      expect(vm.currentLocationName, 'New City');
      expect(vm.weatherData, isNotNull);
      expect(vm.isInitialLoading, isFalse);
    },
  );

  test(
    'HomeViewModel optimistically updates on resetToGps',
    () async {
      final vm = HomeViewModel(
        nowcastService: PrecipitationNowcastService(
          radarProvider: _KnmiStyleRadar(),
          weatherProvider: _OpenMeteoWithMinutely(),
        ),
        locationProvider: _FixedLocationProvider(),
      );

      await vm.setManualLocation(35.0, 139.0, 'Manual City');
      expect(vm.useGps, isFalse);

      final future = vm.resetToGps();
      expect(vm.useGps, isTrue);
      expect(vm.currentLocationName, isNull); // the UI shows "Current Location"

      await future;
      expect(vm.currentLocationName, 'Test'); // from _FixedLocationProvider
    },
  );

  test(
    'HomeViewModel keeps isRadarLoading true after weather arrives until radar finishes',
    () async {
      final radarGate = Completer<void>();
      final vm = HomeViewModel(
        nowcastService: PrecipitationNowcastService(
          radarProvider: _DelayedRadar(radarGate),
          weatherProvider: _OpenMeteoWithMinutely(),
        ),
        locationProvider: _FixedLocationProvider(),
      );

      await vm.loadDashboard.execute(
        const LocationSelection(lat: 52.0, lon: 5.0, name: 'Test'),
      );

      // Dashboard is already visible with weather, while radar is still loading.
      expect(vm.weatherData, isNotNull);
      expect(vm.loadDashboard.running, isFalse);
      expect(vm.isRadarLoading, isTrue);
      expect(vm.radarFrames, isEmpty);

      radarGate.complete();
      await pumpEventQueue();
      expect(vm.isRadarLoading, isFalse);
      expect(vm.radarFrames, isNotEmpty);
    },
  );

  test(
    'HomeViewModel preserves existing radar frames during same-location reload',
    () async {
      final radar = _DelayedRadar(Completer<void>()..complete());
      final vm = HomeViewModel(
        nowcastService: PrecipitationNowcastService(
          radarProvider: radar,
          weatherProvider: _OpenMeteoWithMinutely(),
        ),
        locationProvider: _FixedLocationProvider(),
      );

      await vm.loadDashboard.execute(null);
      await pumpEventQueue();
      expect(vm.radarFrames, isNotEmpty);
      final initialFrames = List<RadarFrame>.from(vm.radarFrames);

      // Simulate a background poll / app resume at the same location with slow KNMI.
      final nextRadarGate = Completer<void>();
      radar.gate = nextRadarGate;
      await vm.loadDashboard.execute(null);

      // Existing frames must stay available while the new radar fetch is in flight,
      // and background polls do not flag an explicit user refresh.
      expect(vm.radarFrames, equals(initialFrames));
      expect(vm.isRadarLoading, isTrue);
      expect(vm.isUserRefreshPending, isFalse);

      nextRadarGate.complete();
      await pumpEventQueue();
      expect(vm.isRadarLoading, isFalse);
      expect(vm.radarFrames, isNotEmpty);

      // Explicit user refresh keeps isUserRefreshPending true until radar completes.
      final refreshRadarGate = Completer<void>();
      radar.gate = refreshRadarGate;
      await vm.refresh();

      expect(vm.loadDashboard.running, isFalse);
      expect(vm.isRadarLoading, isTrue);
      expect(vm.isUserRefreshPending, isTrue);
      expect(vm.radarFrames, equals(initialFrames));

      refreshRadarGate.complete();
      await pumpEventQueue();
      expect(vm.isRadarLoading, isFalse);
      expect(vm.isUserRefreshPending, isFalse);
    },
  );

  test(
    'HomeViewModel tracks isResolvingLocation while waiting for GPS',
    () async {
      final gpsGate = Completer<void>();
      final vm = HomeViewModel(
        nowcastService: PrecipitationNowcastService(
          radarProvider: _KnmiStyleRadar(),
          weatherProvider: _OpenMeteoWithMinutely(),
        ),
        locationProvider: _DelayedLocationProvider(gpsGate),
      );

      final future = vm.loadDashboard.execute(null);
      await pumpEventQueue();

      expect(vm.isInitialLoading, isTrue);
      expect(vm.isResolvingLocation, isTrue);

      gpsGate.complete();
      await future;
      expect(vm.isResolvingLocation, isFalse);
      expect(vm.weatherData, isNotNull);
    },
  );

  test('a reload keeps the radar series until the new one is there', () async {
    final radar = _DelayedRadar(Completer<void>()..complete());
    final vm = HomeViewModel(
      nowcastService: PrecipitationNowcastService(
        radarProvider: radar,
        weatherProvider: _OpenMeteoWithMinutely(),
      ),
      locationProvider: _FixedLocationProvider(),
    );
    await vm.loadDashboard.execute(null);
    await pumpEventQueue();
    expect(vm.weatherData!.minutely.isRadar, isTrue);

    final seen = <bool>{};
    vm.addListener(() => seen.add(vm.weatherData!.minutely.isRadar));
    radar.gate = Completer<void>();
    await vm.poll();
    radar.gate.completeError(Exception('KNMI is down'));
    await pumpEventQueue();
    expect(seen, {true}, reason: 'the headline must not flip');

    // Another place has its own answer.
    radar.gate = Completer<void>();
    await vm.setManualLocation(51, 4, 'Elsewhere');
    expect(vm.weatherData!.minutely.isRadar, isFalse);
  });

  test('clears stale radar frames after outage exceeds freshness window', () async {
    final t0 = DateTime.utc(2026, 12, 27, 14, 20);
    var returnFrames = true;
    final radar = _ToggleRadar(() => returnFrames ? [
      RadarFrame(frameId: 'rv:/v2/radar/a', time: t0, issuedAt: t0),
    ] : const []);
    final vm = HomeViewModel(
      nowcastService: PrecipitationNowcastService(
        radarProvider: radar,
        weatherProvider: _OpenMeteoWithMinutely(),
      ),
      locationProvider: _FixedLocationProvider(),
      radarProvider: radar,
    );

    await withClock(Clock.fixed(t0), () async {
      await vm.loadDashboard.execute(
        const LocationSelection(lat: 51.50853, lon: -0.12574, name: 'London'),
      );
      await pumpEventQueue();
      expect(vm.radarFrames, hasLength(1));
    });

    // Outage 35 minutes later: stale frame must be cleared instead of staying.
    returnFrames = false;
    await withClock(Clock.fixed(t0.add(const Duration(minutes: 35))), () async {
      await vm.poll();
      await pumpEventQueue();
      expect(vm.radarFrames, isEmpty);
    });
  });
}

class _ToggleRadar extends RadarProvider {
  _ToggleRadar(this._frames);
  final List<RadarFrame> Function() _frames;

  @override
  Future<Result<List<RadarFrame>>> fetchRadarFrames({
    double? lat,
    double? lon,
    bool forceRefresh = false,
  }) async => Result.ok(_frames());

  @override
  RadarLayerConfig getLayerConfig(RadarFrame frame) =>
      RadarLayerConfig.tiles('https://example/{z}/{x}/{y}.png');
}
