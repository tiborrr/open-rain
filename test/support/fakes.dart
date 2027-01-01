import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter_weather/data/repositories/settings_repository.dart';
import 'package:flutter_weather/domain/models/dashboard_layout.dart';
import 'package:flutter_weather/domain/models/radar_frame.dart';
import 'package:flutter_weather/domain/models/radar_layer_config.dart';
import 'package:flutter_weather/domain/models/weather_models.dart';
import 'package:flutter_weather/domain/repositories/weather_repository.dart';
import 'package:flutter_weather/providers/location_provider.dart';
import 'package:flutter_weather/providers/radar_provider.dart';
import 'package:flutter_weather/services/rain_alerts_platform.dart';
import 'package:flutter_weather/services/rain_widget_platform.dart';
import 'package:flutter_weather/utils/result.dart';

const utrecht = LocationResult(
  name: 'Utrecht',
  region: 'Nederland',
  latitude: 52.09,
  longitude: 5.12,
);
const groningen = LocationResult(
  name: 'Groningen',
  region: 'Nederland',
  latitude: 53.22,
  longitude: 6.57,
);

/// Dry weather at ([lat], [lon]) from now on, unless [rain] says otherwise.
WeatherData fakeWeather({
  double lat = 52.09,
  double lon = 5.12,
  double temperature = 8,
  List<double>? rain,
  bool updateFailed = false,
  DateTime? updatedAt,
}) {
  final now = clock.now().toUtc();
  final hour = DateTime.utc(now.year, now.month, now.day, now.hour);
  final day = DateTime.utc(now.year, now.month, now.day);
  final values = rain ?? List.filled(24, 0.0);
  return WeatherData(
    current: CurrentWeather(
      temperature: temperature,
      humidity: 80,
      precipitation: 0,
      weatherCode: 3,
      windGust: 30,
      windSpeed: 15,
      feelsLike: 5,
      lat: lat,
      lon: lon,
    ),
    hourly: HourlyForecast(
      times: [for (var i = 0; i < 48; i++) hour.add(Duration(hours: i))],
      temperatures: List.filled(48, 7),
      weatherCodes: List.filled(48, 3),
      rainChances: List.filled(48, rain == null ? 10 : 80),
    ),
    minutely: MinutelyForecast(
      times: [
        for (var i = 0; i < values.length; i++)
          now.add(Duration(minutes: i * 5 - 1)),
      ],
      precipitation: values,
    ),
    daily: DailyForecast(
      times: [for (var i = 0; i < 14; i++) day.add(Duration(days: i))],
      maxTemps: List.filled(14, 9),
      minTemps: List.filled(14, 3),
      weatherCodes: List.filled(14, 61),
      precipitationSums: List.filled(14, 2.5),
      rainChances: List.filled(14, 70),
    ),
    utcOffset: Duration.zero,
    timezone: 'UTC',
    airQuality: AirQuality(aqi: 25, pm2_5: 5, ozone: 40),
    updatedAt: updatedAt ?? now,
    updateFailed: updateFailed,
  );
}

/// Answers each request with [respond], which tests replace.
class FakeWeatherProvider implements WeatherRepository {
  Future<Result<WeatherData>> Function(double lat, double lon) respond =
      (lat, lon) async => Result.ok(fakeWeather(lat: lat, lon: lon));
  int requests = 0;

  @override
  Stream<Result<WeatherData>> fetchWeather({
    required double lat,
    required double lon,
    DateTime? endTime,
    bool forceRefresh = false,
  }) async* {
    requests++;
    yield await respond(lat, lon);
  }

  @override
  Future<Result<MinutelyForecast>> fetchMinutelyForecast({
    required double lat,
    required double lon,
    int forecastSteps = 8,
    bool useCache = true,
  }) async =>
      Result.err(Exception('unused'));
}

/// A radar without images, as when KNMI's quota is used up.
class FakeRadarProvider extends RadarProvider {
  @override
  Future<Result<List<RadarFrame>>> fetchRadarFrames({
    double? lat,
    double? lon,
    bool forceRefresh = false,
  }) async =>
      const Result.ok([]);

  @override
  RadarLayerConfig getLayerConfig(RadarFrame frame) =>
      RadarLayerConfig.tiles('');
}

class FakeLocationProvider implements LocationProvider {
  @override
  Future<bool> needsPermission() async => mustAsk;

  /// Whether the system would ask the user for permission.
  bool mustAsk = false;
  int asked = 0;

  ResolvedLocation location = ResolvedLocation(
    lat: utrecht.lat,
    lon: utrecht.lon,
    name: utrecht.name,
  );
  Future<Result<List<LocationResult>>> Function(String query) search =
      (query) async => const Result.ok([groningen]);
  final List<String> queries = [];

  @override
  Future<ResolvedLocation> getCurrentLocation({bool askPermission = false}) async {
    if (askPermission) asked++;
    return location;
  }

  @override
  Stream<ResolvedLocation> getSignificantLocationUpdates({
    double minDistanceMeters = 1000.0,
  }) =>
      moves.stream;

  /// Where the device moves to.
  // ignore: close_sinks -- lives as long as the test
  final StreamController<ResolvedLocation> moves =
      StreamController.broadcast();

  @override
  Future<Result<List<LocationResult>>> searchLocations(String query) {
    queries.add(query);
    return search(query);
  }
}

class FakeSettings implements SettingsRepository {
  String? key;
  LocationResult? selected;
  List<LocationResult> recent = const [];
  bool imperial = false;
  DashboardLayout layout = const DashboardLayout();

  @override
  Future<DashboardLayout> getDashboardLayout() async => layout;
  @override
  Future<void> saveDashboardLayout(DashboardLayout layout) async =>
      this.layout = layout;

  @override
  Future<bool?> getUseImperialUnits() async => imperial;
  @override
  Future<void> saveUseImperialUnits(bool useImperial) async =>
      imperial = useImperial;
  @override
  Future<String?> getKnmiApiKey() async => key;
  @override
  Future<void> saveKnmiApiKey(String? key) async => this.key = key;
  @override
  Future<LocationResult?> getSelectedPlace() async => selected;
  @override
  Future<void> saveSelectedPlace(LocationResult? place) async =>
      selected = place;
  @override
  Future<List<LocationResult>> getRecentPlaces() async => recent;
  @override
  Future<void> saveRecentPlaces(List<LocationResult> places) async =>
      recent = places;
}

class FakeAlertsPlatform implements RainAlertsPlatform {
  FakeAlertsPlatform({this.isSupported = true});

  @override
  final bool isSupported;
  bool allowed = false;

  /// What the user answers to the system's question.
  bool answer = false;
  int asked = 0;
  bool started = false;

  @override
  Future<bool> hasPermission() async => allowed;
  @override
  Future<bool> requestPermission() async {
    asked++;
    return allowed = answer;
  }

  @override
  Future<void> start() async => started = true;
  @override
  Future<void> stop() async => started = false;
}

class FakeWidgetPlatform implements RainWidgetPlatform {
  bool supported = false;
  int added = 0;
  final List<WeatherData> shown = [];

  @override
  Future<void> initialize() async {}
  @override
  Future<bool> canAdd() async => supported;
  @override
  Future<void> add() async => added++;
  @override
  Future<void> show(WeatherData weather) async => shown.add(weather);
  @override
  Future<void> refresh() async {}
}
