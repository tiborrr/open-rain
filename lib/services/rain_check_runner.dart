import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../constants/knmi_radar_constants.dart';
import '../domain/models/rain_outlook.dart';
import '../domain/models/weather_models.dart';
import '../domain/repositories/weather_repository.dart';
import '../providers/radar_provider.dart';
import '../utils/knmi_api_key_store.dart';
import '../utils/result.dart';
import 'knmi_service.dart';
import 'open_meteo_service.dart';
import 'rain_forecast_analyzer.dart';

/// Last known location of the user, persisted across launches/isolates so the
/// background rain check has coordinates to query without re-requesting GPS.
class RainCheckLocation {
  const RainCheckLocation({required this.lat, required this.lon, this.name});
  final double lat;
  final double lon;
  final String? name;
}

/// Platform-agnostic rain check.
///
/// The background task (Android WorkManager / iOS BGTaskScheduler / a Timer
/// on web) all call [check]. Platform code only owns:
///   * permissions,
///   * how to display the notification,
///   * how/when to wake up this runner.
///
/// Everything else — reading the cached location, querying the radar and [WeatherRepository],
/// running the analyzer, and deduping repeat alerts — lives here so the
/// logic is unit-testable on the Dart VM.
abstract final class RainCheckRunner {
  RainCheckRunner._();

  static const Duration _sameShower = Duration(hours: 1);

  static const String _kLatKey = 'rain_check_last_lat';
  static const String _kLonKey = 'rain_check_last_lon';
  static const String _kNameKey = 'rain_check_last_name';
  static const String _kFollowsDeviceKey = 'rain_alerts_follow_device';
  static const String _kAlertsEnabledKey = 'rain_alerts_enabled';
  static const String _kAlertsOfferedKey = 'rain_alerts_offered';
  static const String _kLastNotifiedStartKey =
      'rain_check_last_notified_start_utc';

  /// Single stateless handle. [SharedPreferencesAsync] has no `getInstance`
  /// step — every call hits the platform store directly, which is what we
  /// want here: the foreground and the background isolate both end up
  /// touching the same on-disk preferences without having to share any
  /// cached instance.
  static SharedPreferencesAsync get _prefs => SharedPreferencesAsync();

  /// Whether the place moves along with the device, or `null` when that was
  /// never decided.
  static Future<bool?> followsDevice() => _prefs.getBool(_kFollowsDeviceKey);

  static Future<void> setFollowsDevice(bool follows) =>
      _prefs.setBool(_kFollowsDeviceKey, follows);

  /// Persist the place to check, so the BG isolate can use it.
  static Future<void> saveLocation(
    double lat,
    double lon, {
    String? name,
  }) async {
    await _prefs.setDouble(_kLatKey, lat);
    await _prefs.setDouble(_kLonKey, lon);
    if (name == null) {
      await _prefs.remove(_kNameKey);
    } else {
      await _prefs.setString(_kNameKey, name);
    }
  }

  /// Whether the user wants alerts, or `null` when they never chose.
  static Future<bool?> alertsEnabled() => _prefs.getBool(_kAlertsEnabledKey);

  static Future<void> setAlertsEnabled(bool enabled) =>
      _prefs.setBool(_kAlertsEnabledKey, enabled);

  /// Whether the user got to choose about alerts, also when they did not yet.
  static Future<bool> alertsOffered() async =>
      await _prefs.getBool(_kAlertsOfferedKey) ?? false;

  static Future<void> setAlertsOffered() =>
      _prefs.setBool(_kAlertsOfferedKey, true);

  /// Read the last-known location, or `null` if none has been stored yet.
  static Future<RainCheckLocation?> readLocation() async {
    final lat = await _prefs.getDouble(_kLatKey);
    final lon = await _prefs.getDouble(_kLonKey);
    if (lat == null || lon == null) return null;
    return RainCheckLocation(
      lat: lat,
      lon: lon,
      name: await _prefs.getString(_kNameKey),
    );
  }

  /// Runs a full rain-check cycle.
  ///
  /// Returns the forecast to notify on, or `null` when either:
  ///   * the user turned alerts off, or
  ///   * no location has been cached yet, or
  ///   * upstream weather provider returned an error, or
  ///   * the analyzer found no imminent rain, or
  ///   * we already notified for the same rain event.
  ///
  /// On a notifiable result, [check] persists the start time of the rain
  /// event before returning, so subsequent invocations within the same
  /// event return `null`.
  static Future<RainForecast?> check({
    WeatherRepository? weatherProvider,
    RadarProvider? radarProvider,
    DateTime? nowUtcOverride,
  }) async {
    if (await alertsEnabled() == false) return null;
    final location = await readLocation();
    if (location == null) return null;

    final now = nowUtcOverride ?? DateTime.now().toUtc();
    final provider = weatherProvider ?? OpenMeteoService();

    final (radar, result) = await (
      _radarSeries(radarProvider, location, now),
      provider.fetchMinutelyForecast(
        lat: location.lat,
        lon: location.lon,
        useCache: false,
      ),
    ).wait;
    final model = result is Ok<MinutelyForecast> ? result.value : null;

    // The radar first, like the headline in the app.
    final minutely = radar == null ? model : _withModel(radar, model);
    if (minutely == null) return null;
    final forecast = RainForecastAnalyzer.analyze(
      minutely: minutely,
      nowUtc: now,
      placeName: location.name,
    );
    if (forecast == null) return null;

    // The start of the same shower moves a little with every forecast.
    final last = DateTime.tryParse(
      await _prefs.getString(_kLastNotifiedStartKey) ?? '',
    );
    if (last != null &&
        forecast.startUtc.difference(last).abs() < _sameShower) {
      return null;
    }
    await _prefs.setString(
      _kLastNotifiedStartKey,
      forecast.startUtc.toIso8601String(),
    );

    return forecast;
  }

  /// iOS gives a check about 30 seconds, and KNMI can take longer.
  static const Duration _radarTimeout = Duration(seconds: 12);

  /// KNMI's radar for the coming hour, or `null` when it is no help.
  static Future<MinutelyForecast?> _radarSeries(
    RadarProvider? provider,
    RainCheckLocation location,
    DateTime nowUtc,
  ) async {
    if (!KnmiRadarConstants.covers(location.lat, location.lon)) return null;
    KNMIService? own;
    try {
      provider ??= own = KNMIService(wmsApiKey: await KnmiApiKeyStore.load());
      final result = await provider
          .fetchPrecipitationSeries(
            lat: location.lat,
            lon: location.lon,
            frames: KNMIService.nextHour(nowUtc),
          )
          .timeout(_radarTimeout);
      if (result case Ok(
        value: final series?,
      ) when RainOutlook.from(series, nowUtc).kind != RainOutlookKind.unknown) {
        return series;
      }
    } catch (e) {
      debugPrint('RainCheckRunner: no radar: $e');
    } finally {
      own?.close();
    }
    return null;
  }

  /// [radar] with what only the [model] knows: whether it is snow or ice, and the
  /// rain after the radar's hour. Without that a long shower would seem short.
  static MinutelyForecast _withModel(
    MinutelyForecast radar,
    MinutelyForecast? model,
  ) {
    if (model == null || model.times.isEmpty) return radar;
    int? indexAt(DateTime time) {
      final i = model.times.lastIndexWhere((t) => !t.isAfter(time));
      return i < 0 || !model.times[i].add(model.step).isAfter(time) ? null : i;
    }

    final times = [...radar.times];
    final precipitation = [...radar.precipitation];
    for (
      var time = times.last.add(radar.step);
      indexAt(time) != null;
      time = time.add(radar.step)
    ) {
      times.add(time);
      precipitation.add(model.precipitation[indexAt(time)!]);
    }
    return MinutelyForecast(
      times: times,
      precipitation: precipitation,
      types: [
        for (final time in times)
          if (indexAt(time) case final i?)
            model.typeAt(i)
          else
            PrecipitationType.rain,
      ],
      isRadar: true,
    );
  }
}
