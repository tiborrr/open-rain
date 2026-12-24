import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_weather/providers/radar_provider.dart';
import 'package:flutter_weather/screens/home_screen.dart';
import 'package:flutter_weather/services/knmi_service.dart';
import 'package:flutter_weather/services/rain_notification_service.dart';
import 'package:flutter_weather/utils/radar_image.dart';
import 'package:flutter_weather/widgets/radar_map.dart';
import 'package:maplibre_platform_interface/maplibre_platform_interface.dart'
    show MapLibreMapState, MapLibrePlatform;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'support/canned_weather.dart';

/// Runs the whole app on canned weather and saves what it looks like to
/// `build/screens/`, in seconds and without a device:
///
///     tool/flutter test test/screens_test.dart
///
/// The background map stays empty here: MapLibre only draws on a device.
void main() {
  setUpAll(_loadFonts);

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.withData({
          'location_last_place': json.encode({
            'lat': _utrecht['latitude'],
            'lon': _utrecht['longitude'],
            'name': 'Utrecht',
          }),
          // The test device is American.
          'use_imperial_units': false,
        });
    MapLibrePlatform.instance = _NoBasemap();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      ..setMockStreamHandler(
        const EventChannel('flutter.baseflow.com/geolocator_updates'),
        MockStreamHandler.inline(onListen: (_, _) {}),
      )
      ..setMockMethodCallHandler(
          const MethodChannel('flutter.baseflow.com/geolocator'),
          (call) async => switch (call.method) {
            'isLocationServiceEnabled' => true,
            'checkPermission' || 'requestPermission' => 2, // while in use
            _ => _utrecht,
          },
        );
  });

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
  }) {
    testWidgets(name, (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 844);
      tester.platformDispatcher.localesTestValue = [locale];
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      tester.platformDispatcher.platformBrightnessTestValue = brightness;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);

      // Radar requests are spaced by the real clock, timers use the test's.
      Future<void> run(Duration time) async {
        const step = Duration(milliseconds: 50);
        for (var t = Duration.zero; t < time; t += step) {
          await tester.runAsync(() => Future<void>.delayed(step));
          await tester.pump(step);
        }
      }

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
        await run(const Duration(milliseconds: 100));
      }
      expect(until(), findsWidgets);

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
      await run(const Duration(milliseconds: 1500)); // the radar image

      await tester.runAsync(() async {
        final image = await (boundary.currentContext!.findRenderObject()!
                as RenderRepaintBoundary)
            .toImage(pixelRatio: 2);
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        final file = File('build/screens/$name.png');
        await file.create(recursive: true);
        await file.writeAsBytes(png!.buffer.asUint8List());
      });

      // The radar images and the queue of requests outlive the page.
      final provider = tester
          .element(find.byType(HomeScreen))
          .read<RadarProvider>();
      (provider as KNMIService).close();
      RadarImageCache.instance.clear();
      await tester.pumpWidget(const SizedBox());
      await run(const Duration(milliseconds: 200));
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
      weather.name.replaceAllMapped(
        RegExp('[A-Z]'),
        (m) => '_${m[0]!.toLowerCase()}',
      ),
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
  );
}

/// Grey where a device shows the map.
class _NoBasemap extends MapLibrePlatform {
  @override
  MapLibreMapState createWidgetState() => _NoBasemapState();
}

class _NoBasemapState extends MapLibreMapState {
  @override
  Widget build(BuildContext context) =>
      const ColoredBox(color: Color(0xFFE4E7EA), child: SizedBox.expand());

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

const _utrecht = {
  'latitude': 52.0907,
  'longitude': 5.1214,
  'timestamp': 0,
  'accuracy': 100.0,
};

/// Tests draw text as boxes unless the real fonts are loaded.
Future<void> _loadFonts() async {
  final manifest = json.decode(await rootBundle.loadString('FontManifest.json'));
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
