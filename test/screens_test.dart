import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_weather/services/rain_notification_service.dart';
import 'package:flutter_weather/widgets/forecast_widgets.dart';
import 'package:flutter_weather/widgets/radar_map.dart';
import 'package:material_ui/material_ui.dart';

import 'support/canned_weather.dart';
import 'support/whole_app.dart';

/// Runs the whole app on canned weather and saves what it looks like to
/// `build/screens/`, in seconds and without a device:
///
///     tool/flutter test test/screens_test.dart
///
/// The background map stays empty here: MapLibre only draws on a device.
void main() {
  setUpAll(_loadFonts);

  setUp(setUpWholeApp);

  /// The radar is there: it can be played.
  Finder radar() => find.byIcon(Icons.play_arrow);

  /// Opens the app, waits for [until] and saves the whole page as one image.
  void screen(
    String name,
    CannedWeather weather, {
    required Finder Function() until,
    Locale locale = const Locale('en'),
    double textScale = 1,
    double width = 390,
    Brightness brightness = Brightness.light,
    ({double lat, double lon}) place = utrecht,
    String placeName = 'Utrecht',
    bool opensDay = false,
  }) {
    testWidgets(name, (tester) async {
      setUpWholeApp(place: place, name: placeName);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 844);
      tester.platformDispatcher.localesTestValue = [locale];
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      tester.platformDispatcher.platformBrightnessTestValue = brightness;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);

      final boundary = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundary,
          child: CannedApp(
            weather,
            rainNotifications: RainNotificationService(),
          ),
        ),
      );
      for (var i = 0; i < 100 && until().evaluate().isEmpty; i++) {
        await runFor(tester, const Duration(milliseconds: 100));
      }
      expect(until(), findsWidgets);
      if (opensDay) {
        final day = find
            .descendant(
              of: find.byType(DailyForecastList),
              matching: find.byType(InkWell),
            )
            .first;
        await tester.ensureVisible(day);
        await tester.tap(day);
        await tester.pump();
      }

      // Tall enough for the whole page, so nothing needs scrolling.
      if (find.byType(Scrollable).evaluate().isNotEmpty) {
        final page = tester.state<ScrollableState>(
          find.byType(Scrollable).first,
        );
        tester.view.physicalSize = Size(
          width,
          844 + page.position.maxScrollExtent,
        );
      }
      await tester.pump();
      await runFor(
        tester,
        const Duration(milliseconds: 1500),
      ); // the radar image

      await tester.runAsync(() async {
        final image =
            await (boundary.currentContext!.findRenderObject()!
                    as RenderRepaintBoundary)
                .toImage(pixelRatio: 2);
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        final file = File('build/screens/$name.png');
        await file.create(recursive: true);
        await file.writeAsBytes(png!.buffer.asUint8List());
      });

      if (weather != CannedWeather.offline) expectNoOverlap(tester);
      await closeWholeApp(tester);
    });
  }

  screen('rain', CannedWeather.rain, until: radar);
  screen('rain_wide', CannedWeather.rain, until: radar, width: 1000);
  screen(
    'rain_dark',
    CannedWeather.rain,
    until: radar,
    brightness: Brightness.dark,
  );
  // Every other kind of weather, so a new one gets its screen by itself.
  for (final weather in CannedWeather.values) {
    if (weather == CannedWeather.rain || weather == CannedWeather.offline) {
      continue;
    }
    screen(
      weather.name,
      weather,
      until: switch (weather.fault) {
        CannedFault.none || CannedFault.gaps => radar,
        _ => () => find.byType(RadarMap),
      },
    );
  }
  screen(
    'offline',
    CannedWeather.offline,
    until: () => find.text('Could not load the weather'),
  );
  screen(
    'rain_german_large_text',
    CannedWeather.rain,
    until: radar,
    locale: const Locale('de'),
    textScale: 2,
    opensDay: true,
  );
  screen(
    'day_dutch',
    CannedWeather.snow,
    until: radar,
    locale: const Locale('nl'),
    opensDay: true,
  );
  screen(
    'london_rain',
    CannedWeather.rain,
    until: radar,
    place: london,
    placeName: 'London',
  );
  screen(
    'london_warning',
    CannedWeather.thunderstorm,
    until: radar,
    place: london,
    placeName: 'London',
  );
}

/// Tests draw text as boxes unless the real fonts are loaded.
Future<void> _loadFonts() async {
  final manifest = json.decode(
    await rootBundle.loadString('FontManifest.json'),
  );
  for (final font in manifest as List) {
    final loader = FontLoader(font['family'] as String);
    for (final file in font['fonts'] as List) {
      loader.addFont(rootBundle.load(file['asset'] as String));
    }
    await loader.load();
  }
  final fonts = Directory(
    '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts',
  );
  // The theme asks for Inter, which is not in the app: devices show their own
  // font instead.
  for (final family in ['Roboto', 'Inter']) {
    final loader = FontLoader(family);
    for (final file in fonts.listSync().whereType<File>()) {
      if (!file.path.contains('/Roboto-')) continue;
      loader.addFont(file.readAsBytes().then(ByteData.sublistView));
    }
    await loader.load();
  }
}
