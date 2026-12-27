import 'dart:convert';

import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_weather/controllers/radar_controller.dart';
import 'package:flutter_weather/domain/models/radar_frame.dart';
import 'package:flutter_weather/l10n/l10n.dart';
import 'package:flutter_weather/services/knmi_service.dart';
import 'package:flutter_weather/services/rainviewer_service.dart';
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
    RadarTileCache.instance.clear();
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

  testWidgets('says when RainViewer tiles fail, retries repeatedly, and recovers', (
    tester,
  ) async {
    var mode = 'http500';
    var tileRequests = 0;
    final tileClient = _StreamingTileClient((request) async {
      tileRequests++;
      return switch (mode) {
        'http500' => http.StreamedResponse(
          Stream.value(const <int>[]),
          500,
          request: request,
        ),
        'closedHeader' => throw http.ClientException(
          'Connection closed before full header was received',
          request.url,
        ),
        'closedBody' => http.StreamedResponse(
          Stream<List<int>>.error(
            http.ClientException(
              'Connection closed while receiving data',
              request.url,
            ),
          ),
          200,
          request: request,
        ),
        _ => http.StreamedResponse(
          Stream.value(_png),
          200,
          request: request,
          headers: const {
            'content-type': 'image/png',
            'cache-control': 'max-age=172800',
            'date': 'Sun, 27 Dec 2026 14:20:00 GMT',
          },
        ),
      };
    });
    final rainViewer = RainViewerService(httpClient: tileClient);
    addTearDown(rainViewer.close);

    final frame = RadarFrame(
      frameId: 'rv:/v2/radar/canned_1',
      time: _start,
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
              provider: rainViewer,
            ),
          ),
        ),
      ),
    );

    // Attempt 0: HTTP 500 -> unavailable banner, hidden legend, panBuffer: 0.
    await load(tester);
    final afterAttempt0 = tileRequests;
    expect(afterAttempt0, greaterThan(0));
    expect(afterAttempt0, lessThanOrEqualTo(4), reason: 'panBuffer: 0');
    expect(find.text('Radar not available right now'), findsOneWidget);
    expect(find.text('mm/h'), findsNothing);
    expect(controller.hasImages, isFalse);

    // Attempt 1 (25s): dropped connection before headers -> must stay
    // unavailable (never treated as dry) and schedule a second retry.
    mode = 'closedHeader';
    await tester.pump(const Duration(seconds: 25));
    await load(tester);
    final afterAttempt1 = tileRequests;
    expect(afterAttempt1, greaterThan(afterAttempt0));
    expect(find.text('Radar not available right now'), findsOneWidget);
    expect(find.text('mm/h'), findsNothing);
    expect(controller.hasImages, isFalse);

    // Attempt 2 (50s backoff): dropped connection mid-body -> still unavailable
    // and keeps retrying.
    mode = 'closedBody';
    await tester.pump(const Duration(seconds: 50));
    await load(tester);
    final afterAttempt2 = tileRequests;
    expect(afterAttempt2, greaterThan(afterAttempt1));
    expect(find.text('Radar not available right now'), findsOneWidget);
    expect(find.text('mm/h'), findsNothing);
    expect(controller.hasImages, isFalse);

    // Attempt 3 (100s backoff): server recovers -> legend and playback return.
    mode = 'ok';
    await tester.pump(const Duration(seconds: 100));
    await load(tester);
    expect(tileRequests, greaterThan(afterAttempt2));
    expect(find.text('Radar not available right now'), findsNothing);
    expect(find.text('mm/h'), findsOneWidget, reason: 'the legend returns');
    expect(controller.hasImages, isTrue);
    await close(tester);
  });

  testWidgets('partial tile failure stays steady and backs off without flipping', (
    tester,
  ) async {
    var badTileWorks = false;
    var badTileRequests = 0;
    final tileClient = _StreamingTileClient((request) async {
      final isBadTile = request.url.path.contains('/7/64/42/');
      if (isBadTile) {
        badTileRequests++;
        await Future<void>.delayed(const Duration(milliseconds: 50));
        if (!badTileWorks) {
          return http.StreamedResponse(
            Stream.value(const <int>[]),
            500,
            request: request,
          );
        }
      }
      return http.StreamedResponse(
        Stream.value(_png),
        200,
        request: request,
        headers: const {
          'content-type': 'image/png',
          'cache-control': 'max-age=172800',
          'date': 'Sun, 27 Dec 2026 14:20:00 GMT',
        },
      );
    });
    final rainViewer = RainViewerService(httpClient: tileClient);
    addTearDown(rainViewer.close);

    final frame = RadarFrame(
      frameId: 'rv:/v2/radar/canned_partial',
      time: _start,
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
              provider: rainViewer,
            ),
          ),
        ),
      ),
    );

    // Attempt 0: good tile loads & caches, bad tile returns 500.
    await load(tester);
    expect(badTileRequests, 1);
    expect(find.text('Radar not available right now'), findsOneWidget);
    expect(find.text('mm/h'), findsNothing);
    expect(controller.hasImages, isFalse);

    // Attempt 1 (25s): good tile comes from cache immediately, bad tile still
    // fails after 50ms -> status must stay missing (no flip to legend/hasImages)
    // and retry backoff must grow to 50s (NOT stay at 25s).
    await tester.pump(const Duration(seconds: 25));
    await tester.pump();
    expect(find.text('Radar not available right now'), findsOneWidget);
    expect(find.text('mm/h'), findsNothing);
    expect(controller.hasImages, isFalse);
    await load(tester);
    expect(badTileRequests, 2);

    // After another 25s (before 50s backoff elapses): no retry yet!
    await tester.pump(const Duration(seconds: 25));
    await load(tester);
    expect(badTileRequests, 2, reason: 'backoff must grow to 50s');

    // After the remaining 25s (50s total): bad tile recovers -> frame becomes
    // current and legend returns.
    badTileWorks = true;
    await tester.pump(const Duration(seconds: 25));
    await load(tester);
    expect(badTileRequests, 3);
    expect(find.text('Radar not available right now'), findsNothing);
    expect(find.text('mm/h'), findsOneWidget);
    expect(controller.hasImages, isTrue);
    await close(tester);
  });
}

class _StreamingTileClient extends http.BaseClient {
  _StreamingTileClient(this._handler);
  final Future<http.StreamedResponse> Function(http.BaseRequest request)
  _handler;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      _handler(request);
}
