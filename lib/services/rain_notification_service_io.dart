import 'dart:io';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:workmanager/workmanager.dart';

import '../l10n/l10n.dart';
import 'rain_alerts_platform.dart';
import 'rain_check_runner.dart';
import 'rain_forecast_analyzer.dart';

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
  Future<void> start() async {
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

  /// [RainCheckRunner.check] also stops by itself once alerts are off, so a
  /// check the system still starts does nothing.
  @override
  Future<void> stop() => Workmanager().cancelByUniqueName(_periodicUniqueName);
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
      final forecast = await RainCheckRunner.check();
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

const String _channelId = 'rain_alerts';
const int _notificationId = 1001;
