import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_weather/l10n/l10n.dart';
import 'package:flutter_weather/main.dart';
import 'package:flutter_weather/providers/radar_provider.dart';
import 'package:flutter_weather/services/rain_notification_service.dart';
import 'package:flutter_weather/utils/radar_image.dart';
import 'package:flutter_weather/view_models/home_view_model.dart';
import 'package:flutter_weather/widgets/basemap_layer.dart';
import 'package:flutter_weather/widgets/radar_map.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../test/support/canned_weather.dart';

/// Runs the real app on each [CannedWeather] that `SMOKE_WEATHER` names, with a
/// comma between them, or against the live services for `live`. Start it with
/// `tool/smoke.sh`, which picks the device and allows location access.
void main() {
  const names = String.fromEnvironment('SMOKE_WEATHER', defaultValue: 'rain');
  final weathers = names.split(',');
  for (final weather in weathers) {
    _testWeather(weather, folder: weathers.length > 1 ? '$weather/' : '');
  }
}

/// The screenshots go to [folder].
void _testWeather(String weather, {required String folder}) {
  final isLive = weather == 'live';
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  /// Radar playback never settles, so pump until [finder] matches.
  Future<void> waitFor(WidgetTester tester, Finder finder) async {
    final end = DateTime.now().add(const Duration(seconds: 90));
    while (finder.evaluate().isEmpty) {
      if (DateTime.now().isAfter(end)) {
        await binding.takeScreenshot('${folder}failure');
        fail('Timed out waiting for $finder');
      }
      await tester.pump(const Duration(milliseconds: 250));
    }
  }

  /// Whether the dashboard still waits for the map, the radar or the rain.
  bool isLoading(WidgetTester tester) {
    final radar = find.byType(RadarMap);
    if (radar.evaluate().isEmpty) return false; // the search page
    final context = tester.element(radar);
    final home = context.read<HomeViewModel>();
    return !BasemapLayer.isIdle ||
        home.loadDashboard.running ||
        home.isRadarLoading ||
        find.text(context.l10n.loadingRadar).evaluate().isNotEmpty;
  }

  Future<void> screenshot(WidgetTester tester, String name) async {
    // Until everything has been there for a second, in which it fades in, but
    // at most 10 seconds. KNMI itself can be later than it seems, so the live
    // services always get those.
    var stillFor = 0;
    for (var i = 0; i < 40 && stillFor < 4; i++) {
      // Playback is faster than the radar requests may go, so it would show
      // moments that have no images yet. Hold it at now.
      final pause = find.byIcon(Icons.pause);
      if (pause.evaluate().isNotEmpty) await tester.tap(pause);
      await tester.pump(const Duration(milliseconds: 250));
      stillFor = isLive || isLoading(tester) ? 0 : stillFor + 1;
    }
    await binding.takeScreenshot('$folder$name');
  }

  /// Screenshots of the rest of the dashboard, then back to the top.
  Future<void> scrollThrough(WidgetTester tester, String name) async {
    // The first scrollable is the dashboard itself. Jump: a drag would move
    // the map or the chart.
    final position = tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position;
    for (var page = 2; position.pixels < position.maxScrollExtent; page++) {
      position.jumpTo(
        (position.pixels + position.viewportDimension * 0.85)
            .clamp(0, position.maxScrollExtent),
      );
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 250));
      }
      await binding.takeScreenshot('$folder${name}_page$page');
    }
    position.jumpTo(0);
    await tester.pump();
  }

  testWidgets('$weather: shows local weather, then that of a searched city', (
    tester,
  ) async {
    if (Platform.isAndroid) await binding.convertFlutterSurfaceToImage();

    // KNMI's free server often drops radar tiles. Report that, but do not fail:
    // the test is about the app, not about KNMI.
    var lostTiles = 0;
    final failTest = FlutterError.onError;
    FlutterError.onError = (details) => details.library == 'image resource service'
        ? lostTiles++
        : failTest?.call(details);
    addTearDown(() => debugPrint('KNMI radar tiles that failed: $lostTiles'));

    // Nothing may stay from the weather before.
    RadarImageCache.instance.clear();
    BasemapLayer.isIdle = false;
    final preferences = SharedPreferencesAsync();
    await preferences.clear();
    // The simulator is American, the weather is not.
    await preferences.setBool('use_imperial_units', false);

    final rainNotifications = RainNotificationService();
    await tester.pumpWidget(
      isLive
          ? MyApp(
              rainNotifications: rainNotifications,
              persistedKnmiApiKey: null,
            )
          : CannedApp(
              CannedWeather.values.byName(weather),
              rainNotifications: rainNotifications,
            ),
    );

    await waitFor(tester, find.byType(RadarMap));
    expect(
      tester.element(find.byType(RadarMap)).read<HomeViewModel>()
          .usingFallbackLocation,
      isFalse,
      reason: 'fell back to Amsterdam: the device location was not used',
    );
    await screenshot(tester, '1_local_weather');
    await scrollThrough(tester, '1_local_weather');

    // The radar some time ahead. Without images there is nothing to play.
    final play = find.byIcon(Icons.play_arrow);
    if (play.evaluate().isNotEmpty) {
      await tester.tap(play);
      // Until it shows a time that is clearly ahead. Playback starts over at
      // the end, so after a fixed time it could show any moment.
      final radar = tester.widget<RadarMap>(find.byType(RadarMap)).controller;
      final ahead = DateTime.now().add(const Duration(minutes: 45));
      for (var i = 0; i < 60; i++) {
        if (radar.currentFrame?.time.isAfter(ahead) ?? false) break;
        await tester.pump(const Duration(milliseconds: 250));
      }
      // The map is under the chart: show both.
      await Scrollable.ensureVisible(
        tester.element(find.byType(RadarMap)),
        alignment: 1,
      );
      await screenshot(tester, '1_radar_later');
      tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position
          .jumpTo(0);
      await tester.pump();
    }

    await tester.tap(find.byIcon(Icons.search));
    await waitFor(tester, find.byType(TextField));
    await tester.enterText(find.byType(TextField), 'Groningen');
    // Several places share the name; the biggest comes first.
    final result = find.widgetWithText(ListTile, 'Groningen');
    await waitFor(tester, result);
    await screenshot(tester, '2_search');
    BasemapLayer.isIdle = false; // the map moves to the city
    await tester.tap(result.first);
    // The search page closes and the dashboard reloads for the new city.
    while (find.byType(TextField).evaluate().isNotEmpty) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    await waitFor(tester, find.byType(RadarMap));
    expect(find.text('Groningen'), findsOneWidget);
    await screenshot(tester, '3_searched_city');

    // The same in the dark theme.
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    await screenshot(tester, '4_dark');
    await scrollThrough(tester, '4_dark');

    // Close the app. Live, let the last tile requests time out before the test
    // framework takes error handling back.
    tester.element(find.byType(RadarMap)).read<RadarProvider>().close();
    await tester.pumpWidget(const SizedBox());
    if (isLive) await Future<void>.delayed(const Duration(seconds: 20));
    FlutterError.onError = failTest;
  }, timeout: const Timeout(Duration(minutes: 6)));
}
