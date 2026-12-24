import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_weather/providers/radar_provider.dart';
import 'package:flutter_weather/screens/home_screen.dart';
import 'package:flutter_weather/services/knmi_service.dart';
import 'package:flutter_weather/utils/radar_image.dart';
import 'package:maplibre_platform_interface/maplibre_platform_interface.dart'
    show MapLibreMapState, MapLibrePlatform;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

/// Lets a test show `CannedApp`, the whole app, without a device: it is in
/// Utrecht and has no background map.
void setUpWholeApp() {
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
}

/// Moves the app's clock and timers [time] ahead, in steps of [step]. Between
/// them the real work gets a moment, like reading the radar images.
Future<void> runFor(
  WidgetTester tester,
  Duration time, {
  Duration step = const Duration(milliseconds: 50),
}) async {
  for (var t = Duration.zero; t < time; t += step) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 2)),
    );
    await tester.pump(step);
  }
}

/// Removes the app, and the radar images and queue of requests that outlive it.
Future<void> closeWholeApp(WidgetTester tester) async {
  final provider = tester
      .element(find.byType(HomeScreen))
      .read<RadarProvider>();
  (provider as KNMIService).close();
  RadarImageCache.instance.clear();
  await tester.pumpWidget(const SizedBox());
  await runFor(tester, const Duration(milliseconds: 200));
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
