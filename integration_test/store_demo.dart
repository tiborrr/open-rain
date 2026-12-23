import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_weather/l10n/l10n.dart';
import 'package:flutter_weather/services/rain_forecast_analyzer.dart';
import 'package:flutter_weather/services/rain_notification_service.dart';
import 'package:flutter_weather/services/rain_widget_service.dart';
import 'package:flutter_weather/utils/rain_intensity_scale.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../test/support/canned_weather.dart';

/// The app on canned rain, for the screenshots on Google Play and the website.
/// Start it with `tool/store_screenshots.sh`. If notifications are allowed, it
/// also shows the rain alert that belongs to that rain.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = SharedPreferencesAsync();
  await prefs.setBool('use_imperial_units', false);
  await prefs.setBool('rain_alerts_enabled', false);
  await prefs.setString('selected_place', _utrecht);
  await const RainWidgetService().initialize();
  runApp(
    CannedApp(
      CannedWeather.rain,
      rainNotifications: RainNotificationService(),
    ),
  );
  await _showAlert();
}

const _utrecht =
    '{"name": "Utrecht", "region": "Utrecht", "lat": 52.0907, "lon": 5.1214}';

Future<void> _showAlert() async {
  final plugin = FlutterLocalNotificationsPlugin();
  await plugin.initialize(
    settings: const InitializationSettings(
      android: AndroidInitializationSettings('ic_stat_rain'),
    ),
  );
  final l10n = deviceLocalizations();
  final now = DateTime.now().toUtc();
  // The first five minutes in which it rains, as on the radar.
  final start = DateTime.fromMillisecondsSinceEpoch(
    (now.millisecondsSinceEpoch ~/ 300000 + 5) * 300000,
    isUtc: true,
  );
  final forecast = RainForecast(
    startUtc: start,
    untilStart: start.difference(now),
    duration: const Duration(minutes: 55),
    placeName: 'Utrecht',
    intensity: RainIntensity.moderate,
  );
  await plugin.show(
    id: 1,
    title: rainNotificationTitle(l10n, forecast, alwaysUse24Hour: true),
    body: rainNotificationBody(l10n, forecast),
    notificationDetails: NotificationDetails(
      android: AndroidNotificationDetails(
        'rain_alerts',
        l10n.rainAlertsChannelName,
        importance: Importance.high,
        priority: Priority.high,
      ),
    ),
  );
}
