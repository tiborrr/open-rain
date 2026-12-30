import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../data/services/open_meteo_api_client.dart';
import '../domain/models/weather_models.dart';
import '../domain/repositories/weather_repository.dart';
import '../utils/cache_store.dart';
import '../utils/result.dart';
import 'weather_alert_analyzer.dart';

/// Open-Meteo client. Composes 4 endpoints (current/minutely, hourly, daily,
/// air quality), analyzes severe weather alerts, and returns enriched [WeatherData].
///
/// All endpoints share one [CacheStore]: the previous implementation
/// inlined identical SharedPreferences logic three times.
class OpenMeteoService implements WeatherRepository {
  OpenMeteoService({
    CacheStore? cacheStore,
    http.Client? httpClient,
    OpenMeteoApiClient? apiClient,
  })  : _cache = cacheStore ?? CacheStore(),
        _client = apiClient ?? OpenMeteoApiClient(httpClient: httpClient);

  /// Cap for how many 15-min steps we ever request from Open-Meteo. Open-Meteo
  /// publishes minutely_15 up to ~16 days; we never need more than the radar
  /// horizon (~2-3 h). Acts as a safety bound on the count derived from
  /// `endTime`.
  static const int _maxMinutelyForecastSteps = 192;

  final CacheStore _cache;
  final OpenMeteoApiClient _client;

  /// Not 'weather_daily_': what an older version of the app saved has no sun
  /// times, UV index, humidity or wind, and counts as fresh for hours.
  static String _dailyKey(double lat, double lon) =>
      'weather_days_${lat}_$lon';

  /// Closes underlying network client.
  void close() {
    _client.close();
  }

  @override
  Stream<Result<WeatherData>> fetchWeather({
    required double lat,
    required double lon,
    DateTime? endTime,
    bool forceRefresh = false,
  }) async* {
    final forecastSteps = _forecastMinutelyStepsFor(endTime);
    final minutelyKey = 'weather_minutely_${lat}_${lon}_$forecastSteps';
    final hourlyKey = 'weather_hourly_${lat}_$lon';
    final dailyKey = _dailyKey(lat, lon);
    final airQualityKey = 'weather_air_quality_${lat}_$lon';

    // 1. Optimistic / SWR: check if cached entries exist for core weather data.
    // On an explicit forceRefresh, skip emitting stale cached data so the UI
    // keeps showing its refresh indicator until fresh network data arrives (and
    // surfaces network errors instead of silently succeeding with stale data).
    var emittedCached = false;
    if (!forceRefresh) {
      final cachedMinutely = await _cache.readStaleDated(minutelyKey);
      final cachedHourly = await _cache.readStaleDated(hourlyKey);
      final cachedDaily = await _cache.readStaleDated(dailyKey);
      final cachedAirQuality = await _cache.readStaleDated(airQualityKey);

      if ((cachedMinutely, cachedHourly, cachedDaily) case (
        final CachedValue minutely,
        final CachedValue hourly,
        final CachedValue daily,
      )) {
        try {
          final weather = _parseWeatherData(
            lat: lat,
            lon: lon,
            minutely: minutely,
            hourly: hourly,
            daily: daily,
            airQuality: cachedAirQuality,
          );
          yield Result.ok(weather);
          emittedCached = true;
        } catch (e) {
          debugPrint('OpenMeteoService: failed to parse cached weather: $e');
        }
      }

      if (emittedCached) {
        final minFresh = await _cache.read(minutelyKey) != null;
        final hrFresh = await _cache.read(hourlyKey) != null;
        final dailyFresh = await _cache.read(dailyKey) != null;
        if (minFresh && hrFresh && dailyFresh) {
          return;
        }
      }
    }

    // 2. Fetch fresh data from network
    try {
      final (minutely, hourly, daily, airQuality) = await (
        _fetchMinutely(lat, lon, forecastSteps, forceRefresh: forceRefresh),
        _fetchHourly(lat, lon, forceRefresh: forceRefresh),
        _fetchDaily(lat, lon, forceRefresh: forceRefresh),
        _fetchAirQuality(lat, lon, forceRefresh: forceRefresh),
      ).wait;

      final weather = _parseWeatherData(
        lat: lat,
        lon: lon,
        minutely: minutely,
        hourly: hourly,
        daily: daily,
        airQuality: airQuality,
      );
      yield Result.ok(weather);
    } on Exception catch (e) {
      if (!emittedCached) {
        yield Result.err(e);
      }
    } catch (e) {
      if (!emittedCached) {
        yield Result.err(Exception(e.toString()));
      }
    }
  }

  WeatherData _parseWeatherData({
    required double lat,
    required double lon,
    required CachedValue minutely,
    required CachedValue hourly,
    required CachedValue daily,
    required CachedValue? airQuality,
  }) {
    final minutelyJson = _jsonMap(minutely.data);
    final hourlyJson = _jsonMap(hourly.data);
    final dailyJson = _jsonMap(daily.data);
    final airQualityJson = _jsonMap(airQuality?.data);
    final offsetSeconds = (minutelyJson['utc_offset_seconds'] as num).toInt();
    final currentMap = Map<String, dynamic>.from(
        minutelyJson['current'] as Map<dynamic, dynamic>);
    // The place that was asked for. Open-Meteo answers with the nearest point
    // of its grid, which would move the pin and look like another place.
    currentMap['latitude'] = lat;
    currentMap['longitude'] = lon;

    final current = CurrentWeather.fromJson(currentMap);
    final minutelyForecast = MinutelyForecast.fromJson(
      minutelyJson['minutely_15'] as Map<String, dynamic>,
      offsetSeconds,
    );
    final hourlyForecast = HourlyForecast.fromJson(
      hourlyJson['hourly'] as Map<String, dynamic>,
      offsetSeconds,
    );
    final alert = WeatherAlertAnalyzer.analyze(
      current: current,
      minutely: minutelyForecast,
      hourly: hourlyForecast,
      currentAt: minutely.savedAt.toUtc(),
      nowUtc: clock.now().toUtc(),
    );

    return WeatherData(
      current: current,
      hourly: hourlyForecast,
      minutely: minutelyForecast,
      daily: DailyForecast.fromJson(
        dailyJson['daily'] as Map<String, dynamic>,
        offsetSeconds,
      ),
      utcOffset: Duration(seconds: offsetSeconds),
      timezone: minutelyJson['timezone'] as String,
      airQuality: airQualityJson['current'] != null
          ? AirQuality.tryParse(
              Map<String, dynamic>.from(
                airQualityJson['current'] as Map<dynamic, dynamic>,
              ),
            )
          : null,
      alert: alert,
      updatedAt: minutely.savedAt.toUtc(),
      updateFailed:
          minutely.fetchFailed || hourly.fetchFailed || daily.fetchFailed,
    );
  }

  static Map<String, dynamic> _jsonMap(dynamic raw) => raw is Map
      ? Map<String, dynamic>.from(raw)
      : const <String, dynamic>{};

  @override
  Future<Result<MinutelyForecast>> fetchMinutelyForecast({
    required double lat,
    required double lon,
    int forecastSteps = 8,
    bool useCache = true,
  }) async {
    try {
      final jsonMap = useCache
          ? _jsonMap((await _fetchMinutely(lat, lon, forecastSteps)).data)
          : await _client.fetchMinutely(
              lat: lat,
              lon: lon,
              forecastSteps: forecastSteps,
            );
      final offsetSeconds = (jsonMap['utc_offset_seconds'] as num).toInt();
      final minutely = MinutelyForecast.fromJson(
        Map<String, dynamic>.from(jsonMap['minutely_15'] as Map),
        offsetSeconds,
      );
      return Result.ok(minutely);
    } on Exception catch (e) {
      return Result.err(e);
    } catch (e) {
      return Result.err(Exception(e.toString()));
    }
  }

  // Use count-based windowing (`past_minutely_15` / `forecast_minutely_15`)
  // instead of `start_minutely_15` / `end_minutely_15`.
  //
  // Open-Meteo with `timezone=auto` interprets absolute `start_*`/`end_*`
  // values as the *location's local time*. Sending UTC ISO strings was
  // therefore being read as local time, which silently shifted the chart
  // window by the location's UTC offset (e.g. 2h of "past" data instead of
  // the requested future window for Europe in DST).
  Future<CachedValue> _fetchMinutely(
    double lat,
    double lon,
    int forecastSteps, {
    bool forceRefresh = false,
  }) =>
      _cache.getOrFetchDated(
        key: 'weather_minutely_${lat}_${lon}_$forecastSteps',
        expiresAt: CacheExpiration.alignedNext(15, 2),
        forceRefresh: forceRefresh,
        fetch: () => _client.fetchMinutely(
          lat: lat,
          lon: lon,
          forecastSteps: forecastSteps,
        ),
      );

  /// Number of 15-min steps from "now" that covers up to [end], inclusive.
  ///
  /// Open-Meteo's first step is the 15 minutes before now, and the last one
  /// must start at or after [end] or the chart would stop before the last
  /// radar frame. That takes two steps more than `ceil(minutesAhead / 15)`.
  int _forecastMinutelyStepsFor(DateTime? end) {
    const fallback = 12; // 3 hours
    if (end == null) return fallback;
    final minutesAhead =
        end.toUtc().difference(clock.now().toUtc()).inMinutes;
    if (minutesAhead <= 0) return 2;
    final steps = ((minutesAhead + 14) ~/ 15) + 2;
    if (steps > _maxMinutelyForecastSteps) return _maxMinutelyForecastSteps;
    return steps;
  }

  Future<CachedValue> _fetchHourly(
    double lat,
    double lon, {
    bool forceRefresh = false,
  }) =>
      _cache.getOrFetchDated(
        key: 'weather_hourly_${lat}_$lon',
        expiresAt: CacheExpiration.alignedNext(60, 2),
        forceRefresh: forceRefresh,
        fetch: () => _client.fetchHourly(lat: lat, lon: lon),
      );

  Future<CachedValue> _fetchDaily(
    double lat,
    double lon, {
    bool forceRefresh = false,
  }) =>
      _cache.getOrFetchDated(
        key: _dailyKey(lat, lon),
        expiresAt: CacheExpiration.alignedNext(360, 5),
        forceRefresh: forceRefresh,
        fetch: () => _client.fetchDaily(lat: lat, lon: lon),
      );

  /// Air quality is not essential: without it the dashboard shows the rest.
  /// The cache keeps the last good answer when a fetch fails.
  Future<CachedValue?> _fetchAirQuality(
    double lat,
    double lon, {
    bool forceRefresh = false,
  }) async {
    try {
      return await _cache.getOrFetchDated(
        key: 'weather_air_quality_${lat}_$lon',
        expiresAt: CacheExpiration.alignedNext(60, 5),
        forceRefresh: forceRefresh,
        fetch: () => _client.fetchAirQuality(lat: lat, lon: lon),
      );
    } catch (e) {
      debugPrint('OpenMeteoService: no air quality: $e');
      return null;
    }
  }
}
