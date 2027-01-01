import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_weather/l10n/l10n.dart';
import 'package:flutter_weather/services/rain_forecast_analyzer.dart';
import 'package:flutter_weather/services/rain_notification_service.dart';
import 'package:flutter_weather/services/rain_widget_service.dart';
import 'package:flutter_weather/utils/rain_intensity_scale.dart';
import 'package:flutter_weather/widgets/basemap_layer.dart';
import 'package:flutter_weather/widgets/forecast_widgets.dart';
import 'package:flutter_weather/widgets/open_umbrella.dart';
import 'package:flutter_weather/widgets/precipitation_chart.dart';
import 'package:flutter_weather/widgets/radar_controls.dart';
import 'package:flutter_weather/widgets/radar_map.dart';
import 'package:flutter_weather/widgets/rain_outlook_card.dart';
import 'package:home_widget/home_widget.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../test/support/canned_weather.dart';
import 'is_loading.dart';

/// The app on canned rain, for the screenshots on Google Play and the website.
/// `tool/store_screenshots.sh` starts it once for each picture, and tells it what
/// the picture shows, its language, and an id for the answer. The app makes the
/// screen ready by itself, checks it, and then writes one line to the log:
///
///     STORE_DEMO <id> ready <the text with the rain that must be on the screen>
///     STORE_DEMO <id> wrong <why>
///
/// It is always 15:10 when the app starts, so the rain starts at 15:35. Only in
/// the dark picture it rains already. The home screen widget and the
/// notifications follow the clock of the device, which the script sets to the
/// same time.
void main() {
  // Flutter takes no start arguments from adb in a release build.
  final request = Process.runSync('getprop', ['debug.open_rain.store_demo']);
  final [screen, language, id] = '${request.stdout}'.trim().split(',');
  final today = DateTime.now();
  final start = DateTime(today.year, today.month, today.day, 15, 10, 10);
  // It has to go on: the radar requests wait for each other.
  final passed = Stopwatch()..start();
  withClock(Clock(() => start.add(passed.elapsed)), () async {
    String answer;
    try {
      answer = 'ready ${await _show(screen, language)}';
    } catch (e, stack) {
      debugPrint('$stack');
      answer = 'wrong ${'$e'.replaceAll('\n', ' ')}';
    }
    debugPrintSynchronously('STORE_DEMO $id $answer');
  });
}

const _updated = '15:10';
const _rainStart = '15:35';
const _utrecht =
    '{"name": "Utrecht", "region": "Utrecht", "lat": 52.0907, "lon": 5.1214}';

final _app = LiveWidgetController(WidgetsBinding.instance);

Future<String> _show(String screen, String language) async {
  WidgetsFlutterBinding.ensureInitialized();
  String? mapError;
  final log = debugPrint;
  debugPrint = (message, {wrapWidth}) {
    if (message?.startsWith('Basemap error') ?? false) mapError = message;
    log(message, wrapWidth: wrapWidth);
  };
  final prefs = SharedPreferencesAsync();
  // The weather of the picture before this one, which can be other weather.
  await prefs.clear();
  await prefs.setBool('use_imperial_units', false);
  await prefs.setBool('rain_alerts_enabled', false);
  await prefs.setString('selected_place', _utrecht);
  final rainsNow = screen == 'dark';
  // Without RainWidgetService.initialize(): that lets the widget get the real
  // weather in the background.
  runApp(
    CannedApp(
      // One picture shows the card while it rains: the umbrella is open.
      rainsNow ? CannedWeather.steadyRain : CannedWeather.rain,
      rainNotifications: RainNotificationService(),
    ),
  );

  // A finder needs the first frame.
  await WidgetsBinding.instance.waitUntilFirstFrameRasterized;
  await _waitFor('the dashboard', () => _has(find.byType(RadarMap)));
  await _untilLoaded();
  switch (screen) {
    case 'map':
      BasemapLayer.isIdle = false; // it gets larger
      await _app.tap(find.byIcon(Icons.open_in_full));
      await _waitFor(
        'the large map',
        () => _has(find.byIcon(Icons.close_fullscreen)),
      );
      await _scrollToTop(find.byType(PrecipitationChart));
      await _untilLoaded();
    case 'forecast':
      await _scrollToTop(find.byType(HourlyForecastList), space: 72);
      await _app.tap(
        find.descendant(
          of: find.byType(DailyForecastList),
          matching: find.text(_l10n.tomorrow),
        ),
      );
      await _waitFor(
        'the details of tomorrow',
        () => _has(find.text(_l10n.dayPartMorning)),
      );
      await _untilLoaded();
  }

  // What would make the picture wrong.
  final headline = _textOf(find.byKey(RainOutlookCard.titleKey));
  final radarTime = _textOf(
    find.descendant(
      of: find.byType(RadarControls),
      matching: find.byType(Text),
    ),
  );
  final brightness = Theme.of(find.byType(RadarMap).evaluate().single)
      .brightness;
  void check(String what, Object? actual, Object? expected) {
    if (actual != expected) throw '$what is "$actual", not "$expected"';
  }

  check('the language', _l10n.localeName, language);
  check(
    'the theme',
    brightness,
    screen == 'dark' ? Brightness.dark : Brightness.light,
  );
  if (!rainsNow && !headline.endsWith(_rainStart)) {
    throw 'the headline is "$headline", without $_rainStart';
  }
  check('the open umbrella', _has(find.byType(OpenUmbrella)), rainsNow);
  final updated = _l10n.updatedFrom(_updated, _l10n.sourceRadar);
  if (!_has(find.text(updated))) throw 'there is no "$updated"';
  check('the time of the radar', radarTime, _updated);
  if (mapError case final error?) throw error;

  return switch (screen) {
    'add-widget' => _addWidget(),
    'widget' => _widgetTitle(headline),
    'alert' => _showAlert(headline),
    _ => headline,
  };
}

AppLocalizations get _l10n => find.byType(RadarMap).evaluate().single.l10n;

bool _has(Finder finder) => finder.evaluate().isNotEmpty;

String _textOf(Finder finder) =>
    (finder.evaluate().firstOrNull?.widget as Text?)?.data ?? '';

Future<void> _waitFor(String what, FutureOr<bool> Function() isThere) async {
  final waited = Stopwatch()..start();
  while (!await isThere()) {
    if (waited.elapsed > const Duration(seconds: 60)) {
      throw 'waited a minute for $what';
    }
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
}

/// Until everything has been there for a second, in which it fades in.
Future<void> _untilLoaded() async {
  var stillFor = 0;
  await _waitFor('the map, the radar and the rain', () {
    stillFor = isLoading() ? 0 : stillFor + 1;
    return stillFor > 10;
  });
  await WidgetsBinding.instance.endOfFrame;
}

/// Scrolls the page until [finder] is [space] below its top.
Future<void> _scrollToTop(Finder finder, {double space = 0}) async {
  final page = find.byType(Scrollable).first;
  final position = _app.state<ScrollableState>(page).position;
  final below = _app.getTopLeft(finder).dy - _app.getTopLeft(page).dy;
  position.jumpTo(position.pixels + below - space);
  await WidgetsBinding.instance.endOfFrame;
}

/// Android asks whether it may add the widget; the script says yes.
Future<String> _addWidget() async {
  await const RainWidgetService().add();
  return '';
}

/// The title of the widget, once the widget has this weather.
Future<String> _widgetTitle(String headline) async {
  await _waitFor('the widget to say "$headline"', () async {
    final saved = await HomeWidget.getWidgetData<String>('rain_widget');
    if (saved == null) return false;
    final content = json.decode(saved) as Map<String, dynamic>;
    final texts = content['texts'] as List<dynamic>;
    return content['updated'] == _updated &&
        (texts.first as Map<String, dynamic>)['title'] == headline;
  });
  return headline;
}

/// Shows the rain alert that belongs to the rain in [headline].
Future<String> _showAlert(String headline) async {
  final plugin = FlutterLocalNotificationsPlugin();
  await plugin.initialize(
    settings: const InitializationSettings(
      android: AndroidInitializationSettings('ic_stat_rain'),
    ),
  );
  final now = clock.now();
  final start = DateTime(now.year, now.month, now.day, 15, 35);
  final forecast = RainForecast(
    startUtc: start.toUtc(),
    untilStart: start.difference(now),
    duration: const Duration(minutes: 55),
    placeName: 'Utrecht',
    intensity: RainIntensity.moderate,
  );
  final title = rainNotificationTitle(_l10n, forecast, alwaysUse24Hour: true);
  if (title != 'Utrecht: $headline') {
    throw 'the alert says "$title" and the headline "$headline"';
  }
  await plugin.show(
    id: 1,
    title: title,
    body: rainNotificationBody(_l10n, forecast),
    notificationDetails: NotificationDetails(
      android: AndroidNotificationDetails(
        'rain_alerts',
        _l10n.rainAlertsChannelName,
        importance: Importance.high,
        priority: Priority.high,
        // After a sound or vibration Android shows a bell for a while.
        playSound: false,
        enableVibration: false,
      ),
    ),
  );
  return title;
}
