import 'dart:convert';

import 'package:clock/clock.dart';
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

/// Neither KNMI nor Open-Meteo gave an answer.
class RainCheckFailed implements Exception {
  const RainCheckFailed();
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

  /// Rain that starts this soon after an announced shower belongs to it: the
  /// forecast moves a little each time.
  static const Duration _sameShower = Duration(minutes: 10);

  /// Alerts follow the device; about 10 km further it is other rain.
  static const double _samePlaceDegrees = 0.1;

  static const String _kLatKey = 'rain_check_last_lat';
  static const String _kLonKey = 'rain_check_last_lon';
  static const String _kNameKey = 'rain_check_last_name';
  static const String _kFollowsDeviceKey = 'rain_alerts_follow_device';
  static const String _kAlertsEnabledKey = 'rain_alerts_enabled';
  static const String _kCheckedKey = 'rain_alerts_last_checked_ms';
  static const String _k24HourKey = 'device_uses_24_hour_clock';
  static const String _kQuietKey = 'rain_alerts_quiet_at_night';
  static const String _kAlertsOfferedKey = 'rain_alerts_offered';
  static const String _kLastShowerKey = 'rain_check_last_shower';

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

  /// Whether a check may alert the user. Who never chose has alerts only from a
  /// version before 1.13, where they were on without a choice: any later version
  /// offers them at its first start. The check also runs for the home screen
  /// widget, so running does not mean that alerts are on.
  static Future<bool> wantsAlerts() async =>
      await alertsEnabled() ?? !await alertsOffered();

  static Future<void> setAlertsEnabled(bool enabled) =>
      _prefs.setBool(_kAlertsEnabledKey, enabled);

  /// The device's clock setting, which a background check cannot see itself.
  static Future<bool> uses24Hour() async =>
      await _prefs.getBool(_k24HourKey) ?? false;

  static Future<void> saveUses24Hour(bool uses24Hour) =>
      _prefs.setBool(_k24HourKey, uses24Hour);

  /// When a check last got an answer (UTC), or `null` when none did.
  static Future<DateTime?> lastChecked() async {
    final ms = await _prefs.getInt(_kCheckedKey);
    return ms == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
  }

  /// Whether the user wants no alerts at night.
  static Future<bool> isQuietAtNight() async =>
      await _prefs.getBool(_kQuietKey) ?? false;

  static Future<void> setQuietAtNight(bool isQuiet) =>
      _prefs.setBool(_kQuietKey, isQuiet);

  /// The user's night, in whole hours on their own clock.
  static const int nightStart = 22;
  static const int nightEnd = 7;

  static bool _isNight(DateTime time) {
    final hour = time.toLocal().hour;
    return hour >= nightStart || hour < nightEnd;
  }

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
  ///   * the user turned alerts off, or wants none at night, or
  ///   * no location has been cached yet, or
  ///   * the analyzer found no imminent rain, or
  ///   * we already notified for the same rain event, unless it gets heavier.
  ///
  /// Throws [RainCheckFailed] when there is no forecast to look at, so that the
  /// system tries again.
  ///
  /// [radar] is the radar's rain series, when the caller has it already: KNMI's
  /// limit is small.
  ///
  /// Call [markNotified] once the user got the notification, so that later
  /// checks do not announce the same shower again.
  static Future<RainForecast?> check({
    WeatherRepository? weatherProvider,
    RadarProvider? radarProvider,
    MinutelyForecast? radar,
    DateTime? nowUtcOverride,
  }) async {
    if (!await wantsAlerts()) return null;
    final location = await readLocation();
    if (location == null) return null;

    final now = nowUtcOverride ?? clock.now().toUtc();
    if (_isNight(now) && await isQuietAtNight()) return null;
    final provider = weatherProvider ?? OpenMeteoService();

    final (series, result) = await (
      radar == null
          ? _radarSeries(radarProvider, location, now)
          : Future.value(radar),
      provider.fetchMinutelyForecast(
        lat: location.lat,
        lon: location.lon,
        useCache: false,
      ),
    ).wait;
    final model = result is Ok<MinutelyForecast> ? result.value : null;

    // The radar first, like the headline in the app.
    final minutely = series == null ? model : _withModel(series, model);
    if (minutely == null) throw const RainCheckFailed();
    await _prefs.setInt(_kCheckedKey, now.millisecondsSinceEpoch);
    final forecast = RainForecastAnalyzer.analyze(
      minutely: minutely,
      nowUtc: now,
      placeName: location.name,
    );
    if (forecast == null) return null;

    final last = await _lastShower();
    if (last != null &&
        (last.lat - location.lat).abs() < _samePlaceDegrees &&
        (last.lon - location.lon).abs() < _samePlaceDegrees &&
        !forecast.startUtc.isAfter(last.end.add(_sameShower))) {
      if (forecast.level > last.level) return forecast;
      // It can last longer than it seemed.
      if (forecast.endUtc.isAfter(last.end)) {
        await _saveShower(location, end: forecast.endUtc, level: last.level);
      }
      return null;
    }
    return forecast;
  }

  /// Remembers that the user knows about the rain in [forecast].
  static Future<void> markNotified(RainForecast forecast) async {
    final location = await readLocation();
    if (location == null) return;
    await _saveShower(location, end: forecast.endUtc, level: forecast.level);
  }

  /// Saves the shower the user knows about, with the heaviest [level] told.
  static Future<void> _saveShower(
    RainCheckLocation location, {
    required DateTime end,
    required int level,
  }) => _prefs.setString(
    _kLastShowerKey,
    json.encode({
      'end': end.toIso8601String(),
      'lat': location.lat,
      'lon': location.lon,
      'level': level,
    }),
  );

  static Future<({DateTime end, double lat, double lon, int level})?>
  _lastShower() async {
    final raw = await _prefs.getString(_kLastShowerKey);
    if (raw == null) return null;
    final map = json.decode(raw) as Map<String, dynamic>;
    return (
      end: DateTime.parse(map['end'] as String),
      lat: (map['lat'] as num).toDouble(),
      lon: (map['lon'] as num).toDouble(),
      level: (map['level'] as num? ?? 0).toInt(),
    );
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
