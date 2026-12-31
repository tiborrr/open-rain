import 'dart:convert';
import 'dart:io';
import 'dart:ui' show PlatformDispatcher;

import 'package:clock/clock.dart';
import 'package:home_widget/home_widget.dart';

import '../data/repositories/settings_repository.dart';
import '../domain/models/weather_models.dart';
import '../l10n/l10n.dart';
import '../utils/clock_format.dart';
import '../utils/knmi_api_key_store.dart';
import '../utils/weather_units.dart';
import 'knmi_service.dart';
import 'open_meteo_service.dart';
import 'precipitation_nowcast_service.dart';
import 'rain_check_runner.dart';
import 'rain_notification_service_io.dart';
import 'rain_widget_content.dart';
import 'rain_widget_platform.dart';

/// The Android widget, drawn by `RainWidgetProvider.kt`. Other devices have
/// none yet.
class RainWidgetService implements RainWidgetPlatform {
  const RainWidgetService();

  static const _provider = 'com.casteleijn.openrain.RainWidgetProvider';

  /// Where `RainWidgetProvider.kt` reads the content.
  static const _contentKey = 'rain_widget';

  /// Whether the user has the widget on a home screen.
  static Future<bool> isInstalled() async =>
      Platform.isAndroid && (await HomeWidget.getInstalledWidgets()).isNotEmpty;

  @override
  Future<void> initialize() async {
    if (!Platform.isAndroid) return;
    await HomeWidget.registerInteractivityCallback(rainWidgetCallback);
    if (await isInstalled()) await scheduleRainChecks();
  }

  @override
  Future<bool> canAdd() async =>
      Platform.isAndroid &&
      await HomeWidget.isRequestPinWidgetSupported() == true;

  @override
  Future<void> add() => HomeWidget.requestPinWidget(
    qualifiedAndroidName: _provider,
  );

  @override
  Future<void> show(WeatherData weather) async {
    if (!await isInstalled()) return;
    final place = await RainCheckRunner.readLocation();
    if (place == null ||
        place.lat != weather.current.lat ||
        place.lon != weather.current.lon) {
      return;
    }
    await _save(weather, place.name);
  }

  @override
  Future<void> refresh() async {
    if (await isInstalled()) await refreshRainWidgetSoon();
  }

  static Future<void> _save(WeatherData weather, String? placeName) async {
    final l10n = deviceLocalizations();
    final useImperial = await SharedPreferencesSettingsRepository()
        .getUseImperialUnits();
    final content = rainWidgetContent(
      l10n: l10n,
      clock: ClockFormat.forDevice(
        l10n.localeName,
        alwaysUse24Hour: await RainCheckRunner.uses24Hour(),
      ),
      units: switch (useImperial) {
        true => WeatherUnits.imperial,
        false => WeatherUnits.metric,
        null => WeatherUnits.forLocale(PlatformDispatcher.instance.locale),
      },
      weather: weather,
      placeName: placeName,
      nowUtc: clock.now().toUtc(),
    );
    await HomeWidget.saveWidgetData<String>(_contentKey, json.encode(content));
    await _draw();
    await HomeWidget.scheduleWidgetUpdates(
      rainWidgetChanges(content),
      qualifiedAndroidName: _provider,
    );
  }

  static Future<void> _draw() =>
      HomeWidget.updateWidget(qualifiedAndroidName: _provider);

  /// Gets the weather the way the dashboard does, so both say the same, and
  /// shows it. Returns that weather, or `null` when there is none. For the
  /// background check.
  static Future<WeatherData?> update() async {
    final place = await RainCheckRunner.readLocation();
    if (place == null) return null;
    final weatherService = OpenMeteoService();
    final radar = KNMIService(wmsApiKey: await KnmiApiKeyStore.load());
    try {
      final nowcast = await PrecipitationNowcastService(
        radarProvider: radar,
        weatherProvider: weatherService,
      ).getNowcast(lat: place.lat, lon: place.lon).last;
      await _save(nowcast.weather, place.name);
      return nowcast.weather;
    } catch (_) {
      // Take "Updating…" away again.
      await _draw();
      rethrow;
    } finally {
      radar.close();
      weatherService.close();
    }
  }
}

/// Runs in the background when the user adds the widget or taps its refresh
/// button. The work itself is a task of its own: the system may end the app as
/// soon as this returns.
@pragma('vm:entry-point')
Future<void> rainWidgetCallback(Uri? _) async {
  await scheduleRainChecks();
  await refreshRainWidgetSoon();
}
