import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_weather/main.dart';
import 'package:flutter_weather/services/rain_notification_service.dart';
import 'package:flutter_weather/view_models/home_view_model.dart';
import 'package:flutter_weather/widgets/radar_map.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../test/support/canned_weather.dart';

/// Runs the real app against the live services, or on [CannedWeather] if
/// `SMOKE_WEATHER` names one. Start it with `tool/smoke.sh`, which picks the
/// device and allows location access.
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  /// Radar playback never settles, so pump until [finder] matches.
  Future<void> waitFor(WidgetTester tester, Finder finder) async {
    final end = DateTime.now().add(const Duration(seconds: 90));
    while (finder.evaluate().isEmpty) {
      if (DateTime.now().isAfter(end)) fail('Timed out waiting for $finder');
      await tester.pump(const Duration(milliseconds: 250));
    }
  }

  Future<void> screenshot(WidgetTester tester, String name) async {
    // Give the map and radar tiles time to arrive.
    for (var i = 0; i < 40; i++) {
      // Playback is faster than the radar requests may go, so it would show
      // moments that have no images yet. Hold it at now.
      final pause = find.byIcon(Icons.pause);
      if (pause.evaluate().isNotEmpty) await tester.tap(pause);
      await tester.pump(const Duration(milliseconds: 250));
    }
    await binding.takeScreenshot(name);
  }

  testWidgets('shows local weather, then the weather of a searched city', (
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

    // main() would wait for an answer to the notification prompt.
    const weather = String.fromEnvironment('SMOKE_WEATHER');
    final rainNotifications = RainNotificationService();
    await tester.pumpWidget(
      weather.isEmpty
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

    await tester.tap(find.byIcon(Icons.search));
    await waitFor(tester, find.byType(TextField));
    await tester.enterText(find.byType(TextField), 'Groningen');
    final result = find.widgetWithText(ListTile, 'Groningen');
    await waitFor(tester, result);
    await tester.tap(result);
    // The search page closes and the dashboard reloads for the new city.
    while (find.byType(TextField).evaluate().isNotEmpty) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    await waitFor(tester, find.byType(RadarMap));
    expect(find.text('Groningen'), findsOneWidget);
    await screenshot(tester, '2_searched_city');

    // Close the app and let the last tile requests time out before the test
    // framework takes error handling back.
    await tester.pumpWidget(const SizedBox());
    await Future<void>.delayed(const Duration(seconds: 20));
    FlutterError.onError = failTest;
  }, timeout: const Timeout(Duration(minutes: 6)));
}
