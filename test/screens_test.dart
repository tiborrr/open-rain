import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:clock/clock.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_weather/controllers/app_update_controller.dart';
import 'package:flutter_weather/domain/models/dashboard_layout.dart';
import 'package:flutter_weather/services/rain_notification_service.dart';
import 'package:flutter_weather/widgets/forecast_widgets.dart';
import 'package:flutter_weather/widgets/radar_map.dart';
import 'package:flutter_weather/widgets/settings_dialog.dart';
import 'package:flutter_weather/widgets/sky_images.dart';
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
  setUpAll(SkyImages.load);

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
    bool opensSettings = false,
    DashboardLayout layout = const DashboardLayout(),
    bool highContrast = false,
    DateTime? at,
    bool hasUpdate = false,
  }) {
    Future<void> show(WidgetTester tester) async {
      setUpWholeApp(place: place, name: placeName, layout: layout);
      if (hasUpdate) {
        final messenger = tester.binding.defaultBinaryMessenger;
        const channel = AppUpdateController.channel;
        messenger.setMockMethodCallHandler(channel, (_) async => 1060);
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      }
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 844);
      tester.platformDispatcher.localesTestValue = [locale];
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      tester.platformDispatcher.platformBrightnessTestValue = brightness;
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          FakeAccessibilityFeatures(highContrast: highContrast);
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
            .at(1); // tomorrow: of today, the parts that are over are gone
        await tester.ensureVisible(day);
        await tester.tap(day);
        await tester.pump();
      }

      if (opensSettings) {
        await tester.tap(find.byIcon(Icons.settings_outlined));
        await runFor(tester, const Duration(seconds: 1));
      }

      // Tall enough for the whole page, so nothing needs scrolling.
      if (find.byType(Scrollable).evaluate().isNotEmpty) {
        final page = tester.state<ScrollableState>(
          opensSettings
              ? find.descendant(
                  of: find.byType(SettingsDialog),
                  matching: find.byType(Scrollable),
                )
              : find.byType(Scrollable).first,
        );
        tester.view.physicalSize = Size(
          width,
          844 + page.position.maxScrollExtent,
        );
      }
      await tester.pump();
      await runFor(
        tester,
        const Duration(milliseconds: 3000),
      ); // the radar image, and the sun on its way to where it is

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

      // The settings lie over the dashboard.
      if (weather != CannedWeather.offline && !opensSettings) {
        expectNoOverlap(tester);
      }
      await closeWholeApp(tester);
    }

    testWidgets(name, (tester) {
      if (at == null) return show(tester);
      // The app's own clock goes on from [at].
      final testClock = clock;
      final shift = at.difference(testClock.now());
      return withClock(
        Clock(() => testClock.now().add(shift)),
        () => show(tester),
      );
    });
  }

  screen('rain', CannedWeather.rain, until: radar);
  screen('rain_wide', CannedWeather.rain, until: radar, width: 1000);
  screen('snow_wide', CannedWeather.snow, until: radar, width: 1000);
  screen(
    'rain_dark',
    CannedWeather.rain,
    until: radar,
    brightness: Brightness.dark,
  );
  for (final brightness in Brightness.values) {
    screen(
      'rain_high_contrast_${brightness.name}',
      CannedWeather.rain,
      until: radar,
      brightness: brightness,
      highContrast: true,
    );
  }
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
  // The sky follows the clock, and the other screens show it as it is now.
  for (final (name, weather, at) in [
    ('sky_summer_noon', CannedWeather.heat, DateTime.utc(2026, 6, 21, 13)),
    ('sky_morning', CannedWeather.dry, DateTime.utc(2026, 9, 11, 8)),
    ('sky_sunset', CannedWeather.dry, DateTime.utc(2026, 9, 11, 18)),
    ('sky_clear_night', CannedWeather.dry, DateTime.utc(2026, 9, 22, 20)),
    ('sky_day_rain', CannedWeather.steadyRain, DateTime.utc(2026, 11, 3, 11)),
    ('sky_day_snow', CannedWeather.snow, DateTime.utc(2026, 1, 12, 9)),
    ('sky_day_fog', CannedWeather.fog, DateTime.utc(2026, 11, 3, 11)),
  ]) {
    screen(name, weather, until: radar, at: at);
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
  // The map and the chart apart, and some parts hidden.
  for (final (name, width) in [('rearranged', 390.0), ('rearranged_wide', 1000.0)]) {
    screen(
      name,
      CannedWeather.rain,
      until: radar,
      width: width,
      layout: const DashboardLayout(
        order: [
          DashboardSection.radarMap,
          DashboardSection.sun,
          DashboardSection.airQuality,
          DashboardSection.daily,
          DashboardSection.rainChart,
          DashboardSection.conditions,
          DashboardSection.hourly,
        ],
        hidden: {DashboardSection.conditions},
      ),
    );
  }
  for (final (name, locale, textScale) in [
    ('settings', const Locale('en'), 1.0),
    ('settings_german_large_text', const Locale('de'), 2.0),
  ]) {
    screen(
      name,
      CannedWeather.rain,
      until: radar,
      locale: locale,
      textScale: textScale,
      opensSettings: true,
      layout: const DashboardLayout(hidden: {DashboardSection.sun}),
    );
  }
  screen('update', CannedWeather.rain, until: radar, hasUpdate: true);
  screen(
    'update_german_large_text_dark',
    CannedWeather.rain,
    until: radar,
    locale: const Locale('de'),
    textScale: 2,
    brightness: Brightness.dark,
    hasUpdate: true,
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
