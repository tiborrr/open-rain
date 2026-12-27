import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_weather/domain/models/radar_frame.dart';
import 'package:flutter_weather/services/rainviewer_service.dart';
import 'package:flutter_weather/utils/radar_palette.dart';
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

  test('parses past frames, validates paths/host, and builds z7 tile config', () async {
    final now = DateTime.utc(2026, 12, 27, 14, 20);
    final t1 = now.subtract(const Duration(minutes: 20)).millisecondsSinceEpoch ~/ 1000;
    final t2 = now.subtract(const Duration(minutes: 10)).millisecondsSinceEpoch ~/ 1000;
    final client = MockClient((request) async {
      expect(request.url, RainViewerService.mapsUri);
      return http.Response(
        json.encode({
          'version': '2.0',
          'host': 'https://tilecache.rainviewer.com',
          'radar': {
            'past': [
              {'time': t2, 'path': '/v2/radar/hash_two'},
              {'time': t1, 'path': '/v2/radar/hash_one'},
              {'time': t2, 'path': '/evil/../../path'},
            ],
          },
        }),
        200,
      );
    });

    final service = RainViewerService(httpClient: client, now: () => now);
    addTearDown(service.close);

    final result = await withClock(
      Clock.fixed(now),
      () => service.fetchRadarFrames(lat: 51.50853, lon: -0.12574),
    );
    final frames = (result as Ok<List<RadarFrame>>).value;
    expect(frames, hasLength(2));
    expect(frames.first.frameId, 'rv:/v2/radar/hash_one');
    expect(frames.last.frameId, 'rv:/v2/radar/hash_two');
    expect(frames.every((f) => f.isMeasured), isTrue);
    expect(service.covers(51.50853, -0.12574), isTrue);
    expect(service.hasPointNowcast(51.50853, -0.12574), isFalse);

    final config = service.getLayerConfig(frames.last);
    expect(
      config.urlTemplate,
      'https://tilecache.rainviewer.com/v2/radar/hash_two/256/{z}/{x}/{y}/2/1_1.png',
    );
    expect(config.maxNativeZoom, RainViewerService.maxNativeZoom);
    expect(config.legendPalette, RadarPalette.universalBlue);
    expect(config.httpClient, same(client));

    // Outside UK & Ireland: no coverage and no network call.
    expect(service.covers(9.06, 7.49), isFalse); // Abuja
    expect(service.covers(-1.29, 36.82), isFalse); // Nairobi
    expect(service.covers(30.0, -40.0), isFalse); // Mid-Atlantic
    final outside = await withClock(
      Clock.fixed(now),
      () => service.fetchRadarFrames(lat: 9.06, lon: 7.49),
    );
    expect((outside as Ok<List<RadarFrame>>).value, isEmpty);
  });

  test('drops outdated feed after one forced retry and ignores untrusted hosts', () async {
    final now = DateTime.utc(2026, 12, 27, 14, 20);
    var calls = 0;
    final stale = now.subtract(const Duration(hours: 2)).millisecondsSinceEpoch ~/ 1000;
    final client = MockClient((_) async {
      calls++;
      return http.Response(
        json.encode({
          'host': 'https://evil.example',
          'radar': {
            'past': [
              {'time': stale, 'path': '/v2/radar/old_hash'},
            ],
          },
        }),
        200,
      );
    });

    final service = RainViewerService(httpClient: client, now: () => now);
    addTearDown(service.close);

    final result = await withClock(
      Clock.fixed(now),
      () => service.fetchRadarFrames(),
    );
    expect((result as Ok<List<RadarFrame>>).value, isEmpty);
    expect(calls, 2);

    // Fallback host stays the trusted RainViewer default.
    final fresh = now.subtract(const Duration(minutes: 5)).millisecondsSinceEpoch ~/ 1000;
    final untrustedClient = MockClient(
      (_) async => http.Response(
        json.encode({
          'host': 'https://evil.example',
          'radar': {
            'past': [
              {'time': fresh, 'path': '/v2/radar/ok_hash'},
            ],
          },
        }),
        200,
      ),
    );
    final untrustedService = RainViewerService(
      httpClient: untrustedClient,
      now: () => now,
    );
    addTearDown(untrustedService.close);
    final okFrames = (await withClock(
      Clock.fixed(now),
      () => untrustedService.fetchRadarFrames(forceRefresh: true),
    ) as Ok<List<RadarFrame>>)
        .value;
    expect(
      untrustedService.getLayerConfig(okFrames.single).urlTemplate,
      startsWith('https://tilecache.rainviewer.com/v2/radar/ok_hash/'),
    );
  });
}
