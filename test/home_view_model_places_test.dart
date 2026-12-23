import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_weather/domain/models/weather_models.dart';
import 'package:flutter_weather/providers/location_provider.dart';
import 'package:flutter_weather/services/precipitation_nowcast_service.dart';
import 'package:flutter_weather/utils/result.dart';
import 'package:flutter_weather/view_models/home_view_model.dart';

import 'support/fakes.dart';

void main() {
  late FakeWeatherProvider weather;
  late FakeLocationProvider location;
  late FakeSettings settings;
  late List<String?> alertPlaces;

  setUp(() {
    weather = FakeWeatherProvider();
    location = FakeLocationProvider();
    settings = FakeSettings();
    alertPlaces = [];
  });

  HomeViewModel create() {
    final vm = HomeViewModel(
      nowcastService: PrecipitationNowcastService(
        radarProvider: FakeRadarProvider(),
        weatherProvider: weather,
      ),
      locationProvider: location,
      settingsRepository: settings,
      onLocationResolved: (lat, lon, name, {required isDevice}) async => alertPlaces.add(name),
    );
    addTearDown(vm.dispose);
    return vm;
  }

  test('a city picked while another loads wins, in both orders', () async {
    for (final slowFirst in [true, false]) {
      final gates = {utrecht.lat: Completer<void>(), groningen.lat: Completer<void>()};
      weather.respond = (lat, lon) async {
        await gates[lat]!.future;
        return Result.ok(fakeWeather(lat: lat, lon: lon, temperature: lat));
      };
      final vm = create();
      final first = vm.selectPlace(utrecht);
      await pumpEventQueue();
      final second = vm.selectPlace(groningen);
      await pumpEventQueue();
      for (final lat in slowFirst
          ? [groningen.lat, utrecht.lat]
          : [utrecht.lat, groningen.lat]) {
        gates[lat]!.complete();
        await pumpEventQueue();
      }
      // Neither caller may hang, or pull-to-refresh would spin forever.
      await Future.wait([first, second]).timeout(const Duration(seconds: 1));

      expect(vm.currentLocationName, 'Groningen');
      expect(vm.weatherData!.current.temperature, groningen.lat);
      expect(vm.loadDashboard.running, isFalse);
    }
  });

  test('a poll leaves a running load alone', () async {
    final gate = Completer<void>();
    weather.respond = (lat, lon) async {
      await gate.future;
      return Result.ok(fakeWeather(lat: lat, lon: lon));
    };
    final vm = create();
    final load = vm.selectPlace(groningen);
    await pumpEventQueue();
    await vm.poll();
    expect(weather.requests, 1);
    gate.complete();
    await load;
    expect(vm.currentLocationName, 'Groningen');
  });

  test('the picked city is back at the next start; GPS clears it', () async {
    final vm = create();
    await vm.selectPlace(utrecht);
    await vm.selectPlace(groningen);
    expect(vm.recentPlaces, [groningen, utrecht]);

    final next = create();
    await next.loadDashboard.execute(null);
    expect(next.currentLocationName, 'Groningen');
    expect(next.useGps, isFalse);
    expect(next.recentPlaces, [groningen, utrecht]);

    await next.resetToGps();
    expect(settings.selected, isNull);
  });

  test('a failed refresh keeps the weather and says so', () async {
    final vm = create();
    await vm.loadDashboard.execute(null);
    final before = vm.weatherData;
    weather.respond = (_, _) async => Result.err(Exception('offline'));
    await vm.refresh();
    expect(vm.weatherData, same(before));
    expect(vm.updateFailed, isTrue);
    expect(vm.isUserRefreshPending, isFalse);
  });

  test('alerts follow real places, not the fallback city', () async {
    location.location = const ResolvedLocation(
      lat: 52.37,
      lon: 4.9,
      name: 'Amsterdam',
      isFallback: true,
    );
    final vm = create();
    await vm.loadDashboard.execute(null);
    await pumpEventQueue();
    expect(alertPlaces, isEmpty);
    await vm.selectPlace(groningen);
    await pumpEventQueue();
    expect(alertPlaces, ['Groningen']);
  });

  test('the location is asked for once, after the user chose it', () async {
    location.mustAsk = true;
    final vm = create();
    await vm.loadDashboard.execute(null);
    expect(vm.needsLocationChoice, isTrue);
    expect(vm.weatherData, isNull);
    expect(location.asked, 0);

    // The user taps "Use my location" and refuses: polls do not ask again.
    await vm.resetToGps();
    expect(vm.needsLocationChoice, isFalse);
    expect(vm.weatherData, isNotNull);
    await vm.poll();
    expect(location.asked, 1);
  });

  test('at the first start a city can be picked instead', () async {
    location.mustAsk = true;
    final vm = create();
    await vm.loadDashboard.execute(null);
    await vm.selectPlace(groningen);
    expect(vm.needsLocationChoice, isFalse);
    expect(vm.currentLocationName, 'Groningen');
    expect(location.asked, 0);
  });

  test('a move during a load is applied after it', () async {
    final gate = Completer<void>();
    weather.respond = (lat, lon) async {
      await gate.future;
      return Result.ok(fakeWeather(lat: lat, lon: lon));
    };
    final vm = create();
    final load = vm.loadDashboard.execute(null);
    await pumpEventQueue();
    location.moves.add(
      ResolvedLocation(lat: groningen.lat, lon: groningen.lon, name: 'Groningen'),
    );
    await pumpEventQueue();
    expect(vm.currentLocationName, 'Utrecht');
    gate.complete();
    await load;
    await pumpEventQueue();
    expect(vm.currentLocationName, 'Groningen');
    expect(vm.weatherData!.current.lat, groningen.lat);
  });

  test('on the move the page stays until the new weather is there', () async {
    final vm = create();
    await vm.loadDashboard.execute(null);
    final gate = Completer<void>();
    weather.respond = (lat, lon) async {
      await gate.future;
      return Result.ok(fakeWeather(lat: lat, lon: lon));
    };
    location.moves.add(
      ResolvedLocation(lat: groningen.lat, lon: groningen.lon, name: 'Groningen'),
    );
    await pumpEventQueue();
    // Name and weather belong together.
    expect(vm.loadDashboard.running, isTrue);
    expect(vm.currentLocationName, 'Utrecht');
    expect(vm.weatherData!.current.lat, utrecht.lat);
    gate.complete();
    await pumpEventQueue();
    expect(vm.currentLocationName, 'Groningen');
    expect(vm.weatherData!.current.lat, groningen.lat);
  });

  test('another city the user picks does clear the page', () async {
    final vm = create();
    await vm.loadDashboard.execute(null);
    weather.respond = (_, _) => Completer<Result<WeatherData>>().future;
    unawaited(vm.selectPlace(groningen));
    await pumpEventQueue();
    expect(vm.weatherData, isNull);
    expect(vm.currentLocationName, 'Groningen');
  });
}
