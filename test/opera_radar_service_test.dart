import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_weather/domain/models/radar_frame.dart';
import 'package:flutter_weather/services/opera_radar_service.dart';
import 'package:flutter_weather/utils/result.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  test('parses observed + forecast frames aligned on :x5 cadence and builds image config', () async {
    final now = DateTime.utc(2026, 12, 27, 19, 49);
    final client = MockClient((request) async {
      expect(request.url, OperaRadarService.framesUri);
      return http.Response(
        json.encode({
          'region': 'uk',
          'source': 'EUMETNET OPERA',
          'license': 'CC BY 4.0',
          'bounds': {
            'west': -1224514,
            'south': 6274861,
            'east': 278299,
            'north': 8670316,
          },
          'width': 896,
          'height': 1428,
          'generated': '2026-12-27T19:49:00Z',
          'latestObserved': '2026-12-27T19:45:00Z',
          'frames': [
            {
              'time': '2026-12-27T19:35:00Z',
              'file': '20261227T1935Z.png',
              'kind': 'observed',
            },
            {
              'time': '2026-12-27T19:40:00Z',
              'file': '20261227T1940Z.png',
              'kind': 'observed',
            },
            {
              'time': '2026-12-27T19:45:00Z',
              'file': '20261227T1945Z.png',
              'kind': 'observed',
            },
            {
              'time': '2026-12-27T19:55:00Z',
              'file': '20261227T1945Z+010m.png',
              'kind': 'forecast',
              'baseTime': '2026-12-27T19:45:00Z',
              'leadMinutes': 10,
            },
            {
              'time': '2026-12-27T20:05:00Z',
              'file': '../evil.png',
              'kind': 'forecast',
              'baseTime': '2026-12-27T19:45:00Z',
              'leadMinutes': 20,
            },
          ],
        }),
        200,
      );
    });

    final service = OperaRadarService(httpClient: client, now: () => now);
    addTearDown(service.close);

    final result = await withClock(
      Clock.fixed(now),
      () => service.fetchRadarFrames(lat: 51.50853, lon: -0.12574),
    );
    expect(result, isA<Ok<List<RadarFrame>>>());
    final frames = (result as Ok<List<RadarFrame>>).value;
    // 19:40 skipped so steps are evenly 10 minutes: 19:35, 19:45, 19:55.
    // ../evil.png is rejected.
    expect(frames, hasLength(3));
    expect(frames[0].time, DateTime.utc(2026, 12, 27, 19, 35));
    expect(frames[0].isMeasured, isTrue);
    expect(frames[1].time, DateTime.utc(2026, 12, 27, 19, 45));
    expect(frames[1].isMeasured, isTrue);
    expect(frames[2].time, DateTime.utc(2026, 12, 27, 19, 55));
    expect(frames[2].isMeasured, isFalse);
    expect(frames[2].issuedAt, DateTime.utc(2026, 12, 27, 19, 45));

    final config = service.getLayerConfig(frames[2]);
    expect(
      config.imageUri,
      Uri.parse(
        'https://open-rain.casteleijn.com/radar/uk/20261227T1945Z+010m.png',
      ),
    );
    expect(config.imageBounds, isNotNull);
    expect(config.imageBounds!.west, closeTo(-11.0, 0.05));
    expect(config.imageBounds!.east, closeTo(2.5, 0.05));
    expect(config.imageBounds!.south, closeTo(49.0, 0.05));
    expect(config.imageBounds!.north, closeTo(61.2, 0.05));
    expect(config.apiClient, isNotNull);
  });

  test('returns empty list when latestObserved is older than RadarFreshness.maxAge', () async {
    final now = DateTime.utc(2026, 12, 27, 19, 45);
    var calls = 0;
    final client = MockClient((request) async {
      calls++;
      return http.Response(
        json.encode({
          'latestObserved': '2026-12-27T18:30:00Z',
          'frames': [
            {
              'time': '2026-12-27T18:30:00Z',
              'file': '20261227T1830Z.png',
              'kind': 'observed',
            },
          ],
        }),
        200,
      );
    });

    final service = OperaRadarService(httpClient: client, now: () => now);
    addTearDown(service.close);

    final result = await withClock(
      Clock.fixed(now),
      () => service.fetchRadarFrames(lat: 51.50853, lon: -0.12574),
    );
    expect((result as Ok<List<RadarFrame>>).value, isEmpty);
    expect(calls, 2, reason: 'invalidates stale cache and retries once');
  });

  test('covers UK and Ireland and refuses out-of-coverage coordinates', () async {
    final service = OperaRadarService(
      httpClient: MockClient((_) async => throw StateError('unexpected fetch')),
    );
    addTearDown(service.close);

    expect(service.covers(51.50853, -0.12574), isTrue); // London
    expect(service.covers(53.3498, -6.2603), isTrue); // Dublin
    expect(service.covers(55.9533, -3.1883), isTrue); // Edinburgh
    expect(service.covers(40.71, -74.01), isFalse); // New York
    expect(service.covers(9.06, 7.49), isFalse); // Abuja

    final outOfRange = await service.fetchRadarFrames(lat: 40.71, lon: -74.01);
    expect((outOfRange as Ok<List<RadarFrame>>).value, isEmpty);
  });
}
