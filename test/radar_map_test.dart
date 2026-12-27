import 'dart:convert';

import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_weather/controllers/radar_controller.dart';
import 'package:flutter_weather/domain/models/radar_frame.dart';
import 'package:flutter_weather/l10n/l10n.dart';
import 'package:flutter_weather/services/knmi_service.dart';
import 'package:flutter_weather/services/opera_radar_service.dart';
import 'package:flutter_weather/utils/knmi_api_client.dart';
import 'package:flutter_weather/utils/radar_image.dart';
import 'package:flutter_weather/widgets/basemap_layer.dart';
import 'package:flutter_weather/widgets/radar_map.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

/// One transparent pixel.
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
);

final _start = DateTime.utc(2026, 12, 23, 9);

/// Frames of 10 minutes from 09:00, from the nowcast of [issued] minutes later.
List<RadarFrame> _frames({int count = 1, int issued = 0}) => [
  for (var i = 0; i < count; i++)
    RadarFrame(
      frameId: 'frame$i',
      time: _start.add(Duration(minutes: i * 10)),
      issuedAt: _start.add(Duration(minutes: issued)),
    ),
];

void main() {
  late bool works;
  late List<Uri> requests;
  late KnmiApiClient client;
  late RadarController controller;

  setUp(() {
    BasemapLayer.enabled = false;
    RadarImageCache.instance.clear();
    works = true;
    requests = [];
    client = KnmiApiClient(
      httpClient: MockClient((request) async {
        requests.add(request.url);
        return works
            ? http.Response.bytes(_png, 200)
            : http.Response('down', 500);
      }),
    );
    controller = RadarController();
  });

  Future<void> show(WidgetTester tester, {double lat = 52.09}) =>
      tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(400, 800),
              alwaysUse24HourFormat: true,
            ),
            child: Scaffold(
              body: RadarMap(
                lat: lat,
                lon: 5.12,
                controller: controller,
                provider: KNMIService(apiClient: client),
              ),
            ),
          ),
        ),
      );

  // Images decode outside the test's own clock.
  Future<void> load(WidgetTester tester) async {
    for (var i = 0; i < 15; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      await tester.pump(const Duration(milliseconds: 160));
    }
  }

  Future<void> close(WidgetTester tester) async {
    controller.pause();
    await tester.pumpWidget(const SizedBox());
    client.close();
    controller.dispose();
  }

  testWidgets('says when the radar is missing, and tries it again', (
    tester,
  ) async {
    works = false;
    controller.updateFrames(_frames());
    await show(tester);
    await load(tester);
    expect(find.text('Radar not available right now'), findsOneWidget);
    expect(find.text('mm/h'), findsNothing);
    expect(controller.hasImages, isFalse);

    works = true;
    await tester.pump(const Duration(seconds: 25));
    await load(tester);
    expect(requests, hasLength(2));
    expect(find.text('Radar not available right now'), findsNothing);
    expect(find.text('mm/h'), findsOneWidget, reason: 'the legend');
    expect(controller.hasImages, isTrue);
    await close(tester);
  });

  testWidgets('loads one image for now, and the next ones on play', (
    tester,
  ) async {
    controller.updateFrames(_frames(count: 8), now: _start);
    await show(tester);
    await load(tester);
    expect(requests, hasLength(1));
    // The whole radar area, so another place needs no new image.
    expect(requests.single.queryParameters['BBOX'], '0,6257114,1208530,7553154');
    await show(tester, lat: 53);
    await load(tester);
    expect(requests, hasLength(1));

    // A new map, as after a search, shows the image without a request.
    await tester.pumpWidget(const SizedBox());
    await show(tester);
    await load(tester);
    expect(find.text('mm/h'), findsOneWidget);
    expect(requests, hasLength(1));

    controller.play();
    await tester.pump();
    controller.pause();
    await load(tester);
    expect(requests, hasLength(4));
    await close(tester);
  });

  testWidgets('buttons zoom and enlarge the map', (tester) async {
    controller.updateFrames(_frames(), now: _start);
    await show(tester);
    await load(tester);
    final before = tester.getSize(find.byType(FlutterMap)).height;
    expect(find.byTooltip('Center map'), findsNothing);
    expect(find.byTooltip('Zoom in'), findsNothing, reason: 'little room');
    await tester.tap(find.byTooltip('Enlarge map'));
    await tester.pump();
    expect(tester.getSize(find.byType(FlutterMap)).height, greaterThan(before));
    await tester.tap(find.byTooltip('Zoom in'));
    await tester.pump();
    await tester.tap(find.byTooltip('Center map'));
    await tester.pump();
    await tester.tap(find.byTooltip('Shrink map'));
    await tester.pump();
    expect(tester.getSize(find.byType(FlutterMap)).height, before);
    await close(tester);
  });

  testWidgets('a new nowcast replaces the image, or says how old it is', (
    tester,
  ) async {
    controller.updateFrames(_frames(), now: _start);
    await show(tester);
    await load(tester);

    controller.updateFrames(_frames(issued: 5), now: _start);
    await load(tester);
    expect(requests, hasLength(2), reason: 'the forecast changed');

    works = false;
    controller.updateFrames(_frames(issued: 10), now: _start);
    await load(tester);
    expect(find.text('Radar forecast made at 09:05'), findsOneWidget);
    expect(find.text('mm/h'), findsOneWidget);

    controller.updateFrames(_frames(issued: 60), now: _start);
    await load(tester);
    expect(find.text('Radar not available right now'), findsOneWidget);
    await close(tester);
  });

  test('KNMI images cover the area of its capabilities', () {
    final config = KNMIService(apiClient: client).getLayerConfig(
      _frames().single,
    );
    final LatLngBounds bounds = config.imageBounds!;
    expect(bounds.west, closeTo(0, 0.001));
    expect(bounds.south, closeTo(48.8953, 0.001));
    expect(bounds.east, closeTo(10.8564, 0.001));
    expect(bounds.north, closeTo(55.9736, 0.001));
  });

  testWidgets('says when OPERA radar image fails, retries, and recovers', (
    tester,
  ) async {
    var operaWorks = false;
    var operaRequests = 0;
    final operaClient = KnmiApiClient(
      httpClient: MockClient((request) async {
        operaRequests++;
        return operaWorks
            ? http.Response.bytes(_png, 200)
            : http.Response('down', 500);
      }),
    );
    final opera = OperaRadarService(apiClient: operaClient);
    addTearDown(opera.close);

    final frame = RadarFrame(
      frameId: 'opera:20261227T1945Z+010m.png',
      time: _start.add(const Duration(minutes: 10)),
      issuedAt: _start,
    );
    controller.updateFrames([frame], now: _start);

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(390, 800),
            alwaysUse24HourFormat: true,
          ),
          child: Scaffold(
            body: RadarMap(
              lat: 51.50853,
              lon: -0.12574,
              controller: controller,
              provider: opera,
            ),
          ),
        ),
      ),
    );

    await load(tester);
    expect(operaRequests, 1);
    expect(find.text('Radar not available right now'), findsOneWidget);
    expect(find.text('mm/h'), findsNothing);
    expect(controller.hasImages, isFalse);

    operaWorks = true;
    await tester.pump(const Duration(seconds: 25));
    await load(tester);
    expect(operaRequests, 2);
    expect(find.text('Radar not available right now'), findsNothing);
    expect(find.text('mm/h'), findsOneWidget, reason: 'the legend returns');
    expect(controller.hasImages, isTrue);
    await close(tester);
  });
}
