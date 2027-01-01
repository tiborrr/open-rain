import 'dart:convert';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_weather/domain/models/dashboard_layout.dart';
import 'package:flutter_weather/providers/radar_provider.dart';
import 'package:flutter_weather/screens/home_screen.dart';
import 'package:flutter_weather/utils/radar_image.dart';
import 'package:maplibre_platform_interface/maplibre_platform_interface.dart'
    show MapLibreMapState, MapLibrePlatform;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

/// Lets a test show `CannedApp`, the whole app, without a device: it is in
/// Utrecht (or [place]) and has no background map.
void setUpWholeApp({
  ({double lat, double lon}) place = utrecht,
  String name = 'Utrecht',
  DashboardLayout layout = const DashboardLayout(),
}) {
  SharedPreferencesAsyncPlatform.instance =
      InMemorySharedPreferencesAsync.withData({
        'location_last_place': json.encode({
          'lat': place.lat,
          'lon': place.lon,
          'name': name,
        }),
        // The test device is American.
        'use_imperial_units': false,
        'dashboard_layout': json.encode(layout.toJson()),
      });
  MapLibrePlatform.instance = _NoBasemap();
  final position = {
    'latitude': place.lat,
    'longitude': place.lon,
    'timestamp': 0,
    'accuracy': 100.0,
  };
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
        _ => position,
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
  provider.close();
  RadarImageCache.instance.clear();
  await tester.pumpWidget(const SizedBox());
  // Until a request that KNMI never answers has timed out.
  await runFor(
    tester,
    const Duration(seconds: 20),
    step: const Duration(seconds: 1),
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

/// Where the device is.
const utrecht = (lat: 52.0907, lon: 5.1214);
const london = (lat: 51.50853, lon: -0.12574);

/// Fails when a text lies over another text or over the rain chart. What the
/// chart itself writes on its plot is not checked.
void expectNoOverlap(WidgetTester tester, {String? reason}) {
  final chart = find.byType(LineChart);
  final inChart = find
      .descendant(of: chart, matching: find.byType(RichText))
      .evaluate()
      .toSet();
  final boxes = <(String, Rect)>[
    ('the rain chart', tester.getRect(chart)),
    for (final element in find.byType(RichText).evaluate())
      if (!inChart.contains(element))
        if ((element.widget as RichText).text.toPlainText() case final text
            when text.trim().isNotEmpty)
          (text, _rectOf(element.renderObject! as RenderBox)),
  ];
  final overlaps = [
    for (final (i, (text, box)) in boxes.indexed)
      for (final (other, otherBox) in boxes.skip(i + 1))
        // Lines of text may touch.
        if (box.deflate(1).overlaps(otherBox.deflate(1))) '"$text" and "$other"',
  ];
  expect(overlaps, isEmpty, reason: reason);
}

Rect _rectOf(RenderBox box) =>
    MatrixUtils.transformRect(box.getTransformTo(null), Offset.zero & box.size);
