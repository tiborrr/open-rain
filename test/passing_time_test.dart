import 'package:clock/clock.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_weather/services/rain_notification_service.dart';
import 'package:material_ui/material_ui.dart';

import 'support/canned_weather.dart';
import 'support/whole_app.dart';

/// Leaves the whole app open for an hour, in every weather. Every other test
/// and screenshot shows a single moment, so they cannot see that something
/// stands still.
void main() {
  setUp(setUpWholeApp);

  for (final weather in CannedWeather.values) {
    if (weather == CannedWeather.offline) continue; // no page to look at

    testWidgets('the page keeps up with the time in ${weather.name}', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 4000); // the whole page
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        CannedApp(weather, rainNotifications: RainNotificationService()),
      );
      await runFor(tester, const Duration(seconds: 5));

      // Every minute: the data is new every five, which hides a page that
      // stands still in between.
      for (var minutes = 0; minutes <= 60; minutes++) {
        final chart = tester.widget<LineChart>(find.byType(LineChart));
        final start = DateTime.fromMillisecondsSinceEpoch(
          chart.data.minX.toInt(),
        );
        expect(
          clock.now().difference(start).inSeconds,
          inInclusiveRange(-60, 120),
          reason: 'the rain chart starts at now, $minutes minutes on',
        );
        await runFor(
          tester,
          const Duration(minutes: 1),
          step: const Duration(seconds: 15),
        );
      }
      await closeWholeApp(tester);
    });
  }
}
