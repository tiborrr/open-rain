import 'dart:io';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:workmanager/workmanager.dart';

import '../domain/models/weather_models.dart';
import '../l10n/l10n.dart';
import 'rain_alerts_platform.dart';
import 'rain_check_runner.dart';
import 'rain_forecast_analyzer.dart';
import 'rain_widget_service_io.dart';

/// Mobile (iOS + Android) rain alerts: local notifications and a periodic
/// background check. See [RainAlertsPlatform].
class PlatformRainNotificationService implements RainAlertsPlatform {
  PlatformRainNotificationService();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  Future<void>? _initialized;

  @override
  bool get isSupported => Platform.isAndroid || Platform.isIOS;

  AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
  IOSFlutterLocalNotificationsPlugin? get _ios =>
      _plugin.resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin>();

  Future<void> _initialize() =>
      _initialized ??= _plugin.initialize(settings: _initializationSettings);

  @override
  Future<bool> hasPermission() async {
    await _initialize();
    if (_android case final android?) {
      return await android.areNotificationsEnabled() ?? false;
    }
    return (await _ios?.checkPermissions())?.isEnabled ?? false;
  }

  @override
  Future<bool> requestPermission() async {
    await _initialize();
    if (_android case final android?) {
      return await android.requestNotificationsPermission() ?? false;
    }
    return await _ios?.requestPermissions(alert: true, sound: true) ?? false;
  }

  @override
  Future<void> start() => scheduleRainChecks();

  /// [RainCheckRunner.check] also stops by itself once alerts are off, so a
  /// check the system still starts does nothing. The home screen widget needs
  /// the checks too.
  @override
  Future<void> stop() async {
    if (await RainWidgetService.isInstalled()) return;
    await _cancelRainChecks();
  }
}

/// Starts the regular check, for the alerts and for the home screen widget.
Future<void> scheduleRainChecks() async {
  await Workmanager().initialize(_rainCheckCallbackDispatcher);
  await Workmanager().registerPeriodicTask(
    _periodicUniqueName,
    _periodicTaskName,
    // Android minimum is 15 min. iOS ignores this and uses the frequency
    // registered in AppDelegate.swift (BGTaskScheduler), which must match
    // the identifier in Info.plist.
    frequency: const Duration(minutes: 15),
    initialDelay: const Duration(minutes: 1),
    existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
    constraints: Constraints(networkType: NetworkType.connected),
  );
}

Future<void> _cancelRainChecks() =>
    Workmanager().cancelByUniqueName(_periodicUniqueName);

/// Updates the home screen widget as soon as the system allows it. Also
/// without a network: the widget then stops saying that it is updating.
Future<void> refreshRainWidgetSoon() async {
  await Workmanager().initialize(_rainCheckCallbackDispatcher);
  await Workmanager().registerOneOffTask(
    _widgetTaskName,
    _widgetTaskName,
    existingWorkPolicy: ExistingWorkPolicy.replace,
  );
}

/// Asks for nothing: [PlatformRainNotificationService.requestPermission] does
/// that once the user turns alerts on.
const _initializationSettings = InitializationSettings(
  android: AndroidInitializationSettings('ic_stat_rain'),
  iOS: DarwinInitializationSettings(
    requestAlertPermission: false,
    requestSoundPermission: false,
    requestBadgePermission: false,
  ),
);

// =============================================================================
// Background isolate entry point.
// Must be a TOP-LEVEL function annotated with @pragma('vm:entry-point') so
// the Dart VM keeps it around for Workmanager's isolate spawner to find.
// =============================================================================

@pragma('vm:entry-point')
void _rainCheckCallbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    // We are running in a fresh isolate. Flutter bindings are set up by
    // Workmanager, but plugin registrants for the BG isolate still have to
    // be re-initialized before touching any MethodChannel-backed plugins.
    DartPluginRegistrant.ensureInitialized();
    try {
      // The app's own localizations do this, but there is no app here.
      await initializeDateFormatting();
      if (task == _widgetTaskName) {
        await RainWidgetService.update();
        return true;
      }
      final hasWidget = await RainWidgetService.isInstalled();
      final radar = hasWidget ? await _updateWidget() : null;
      // Who never chose has alerts only from before there was a choice, so
      // then the check does not run for the widget.
      final wantsAlerts = await RainCheckRunner.alertsEnabled() ?? !hasWidget;
      if (!wantsAlerts) {
        if (!hasWidget) await _cancelRainChecks();
        return true;
      }
      final forecast = await RainCheckRunner.check(radar: radar);
      if (forecast != null) {
        final plugin = FlutterLocalNotificationsPlugin();
        await plugin.initialize(
          settings: _initializationSettings,
        );
        await _showRainNotification(plugin, forecast);
        await RainCheckRunner.markNotified(forecast);
      }
      return true;
    } catch (e, st) {
      debugPrint('Rain check BG task failed: $e\n$st');
      // Returning false asks WorkManager to retry per its backoff policy.
      return false;
    }
  });
}

/// Updates the home screen widget and returns the radar's rain series, if any.
/// A failure must not stop the alerts.
Future<MinutelyForecast?> _updateWidget() async {
  try {
    final minutely = (await RainWidgetService.update())?.minutely;
    return minutely != null && minutely.isRadar ? minutely : null;
  } catch (e) {
    debugPrint('Rain widget: no update: $e');
    return null;
  }
}

Future<void> _showRainNotification(
  FlutterLocalNotificationsPlugin plugin,
  RainForecast forecast,
) async {
  final l10n = deviceLocalizations();
  final title = rainNotificationTitle(
    l10n,
    forecast,
    alwaysUse24Hour: await RainCheckRunner.uses24Hour(),
  );
  await plugin.show(
    id: _notificationId,
    title: title,
    body: rainNotificationBody(l10n, forecast),
    notificationDetails: NotificationDetails(
      android: AndroidNotificationDetails(
        _channelId,
        l10n.rainAlertsChannelName,
        channelDescription: l10n.rainAlertsChannelDescription,
        importance: Importance.high,
        priority: Priority.high,
      ),
      iOS: const DarwinNotificationDetails(
        presentAlert: true,
        presentSound: true,
      ),
    ),
  );
}

// -----------------------------------------------------------------------------
// Identifiers. `_periodicUniqueName` MUST match the BGTaskScheduler identifier
// in ios/Runner/Info.plist and the `registerPeriodicTask(withIdentifier:)` call
// in ios/Runner/AppDelegate.swift — iOS uses the identifier to route
// BGAppRefreshTasks back to this plugin.
// -----------------------------------------------------------------------------
const String _periodicUniqueName = 'com.casteleijn.openrain.rainCheck';
const String _periodicTaskName = 'rainCheck';
const String _widgetTaskName = 'rainWidget';

const String _channelId = 'rain_alerts';
const int _notificationId = 1001;
