import 'dart:async';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_weather/models/radar_frame.dart';
import 'package:flutter_weather/services/rainviewer_service.dart';
import 'package:flutter_weather/utils/cache_store.dart';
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

  group('RainViewerService HTTP Handling', () {
    test('fetchRadarFrames successfully decodes frames on 200 OK', () async {
      final nowSec = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
      final mockClient = MockClient((request) async {
        expect(request.headers['Accept'], 'application/json');
        return http.Response(
          json.encode({
            'radar': {
              'past': [
                {'time': nowSec - 600, 'path': '/v2/radar/1'},
              ],
              'nowcast': [
                {'time': nowSec + 600, 'path': '/v2/radar/2'},
              ],
            },
          }),
          200,
        );
      });

      final service = RainViewerService(
        cacheStore: CacheStore(),
        httpClient: mockClient,
      );
      addTearDown(service.close);

      final result = await service.fetchRadarFrames(forceRefresh: true);
      expect(result, isA<Ok<List<RadarFrame>>>());
      final frames = (result as Ok<List<RadarFrame>>).value;
      expect(frames.length, 2);
      expect(frames.first.frameId, '/v2/radar/1');
      expect(frames.last.frameId, '/v2/radar/2');
    });

    test('fetchRadarFrames returns Result.err on non-200 HTTP response', () async {
      final mockClient = MockClient((request) async {
        return http.Response('Internal Server Error', 500);
      });

      final service = RainViewerService(
        cacheStore: CacheStore(),
        httpClient: mockClient,
      );
      addTearDown(service.close);

      final result = await service.fetchRadarFrames(forceRefresh: true);
      expect(result, isA<Err<List<RadarFrame>>>());
      final err = (result as Err<List<RadarFrame>>).error;
      expect(err.toString(), contains('HTTP 500'));
    });

    test('fetchRadarFrames returns Result.err on timeout', () async {
      final mockClient = MockClient((request) async {
        throw TimeoutException('Request timed out');
      });

      final service = RainViewerService(
        cacheStore: CacheStore(),
        httpClient: mockClient,
      );
      addTearDown(service.close);

      final result = await service.fetchRadarFrames(forceRefresh: true);
      expect(result, isA<Err<List<RadarFrame>>>());
      final err = (result as Err<List<RadarFrame>>).error;
      expect(err.toString(), contains('timed out'));
    });
  });
}
