import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_weather/utils/knmi_api_client.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  group('KnmiApiClient HTTP & Rate Limiting', () {
    test('returns KnmiSuccess on 200 OK response', () async {
      final mockClient = MockClient((request) async {
        return http.Response('{"status": "ok"}', 200);
      });

      final client = KnmiApiClient(httpClient: mockClient);
      addTearDown(client.close);

      final result = await client.get(Uri.parse('https://example.com/test'));
      expect(result, isA<KnmiSuccess>());
      final success = result as KnmiSuccess;
      expect(success.response.body, '{"status": "ok"}');
    });

    test('returns KnmiError on non-200 non-quota error response', () async {
      final mockClient = MockClient((request) async {
        return http.Response('Server Error', 500);
      });

      final client = KnmiApiClient(httpClient: mockClient);
      addTearDown(client.close);

      final result = await client.get(Uri.parse('https://example.com/test'));
      expect(result, isA<KnmiError>());
      final error = result as KnmiError;
      expect(error.statusCode, 500);
      expect(error.body, 'Server Error');
    });

    test('switches to anonymous fallback and retries on 403 Quota exceeded', () async {
      var callCount = 0;
      final requestedHosts = <String>[];

      final mockClient = MockClient((request) async {
        callCount++;
        requestedHosts.add(request.url.host);
        if (callCount == 1) {
          return http.Response('{"error": "Quota exceeded"}', 403);
        }
        return http.Response('{"data": "fallback_ok"}', 200);
      });

      final client = KnmiApiClient(httpClient: mockClient);
      addTearDown(client.close);

      final result = await client.get(
        Uri.parse('https://api.dataplatform.knmi.nl/test'),
        headers: {'Authorization': 'test-key'},
      );

      expect(result, isA<KnmiSuccess>());
      final success = result as KnmiSuccess;
      expect(success.response.body, '{"data": "fallback_ok"}');
      expect(requestedHosts, [
        'api.dataplatform.knmi.nl',
        'anonymous.api.dataplatform.knmi.nl',
      ]);
    });

    test('getBytes returns byte array on success', () async {
      final mockClient = MockClient((request) async {
        return http.Response.bytes([1, 2, 3, 4], 200);
      });

      final client = KnmiApiClient(httpClient: mockClient);
      addTearDown(client.close);

      final bytes = await client.getBytes(Uri.parse('https://example.com/tile.png'));
      expect(bytes, isNotNull);
      expect(bytes, [1, 2, 3, 4]);
    });

    test('returns KnmiError with status 408 on timeout', () async {
      final mockClient = MockClient((request) async {
        throw TimeoutException('Request took too long');
      });

      final client = KnmiApiClient(httpClient: mockClient);
      addTearDown(client.close);

      final result = await client.get(Uri.parse('https://example.com/timeout'));
      expect(result, isA<KnmiError>());
      final error = result as KnmiError;
      expect(error.statusCode, 408);
      expect(error.body, contains('timed out'));
    });
  });

  test('a refused key: says so, and anonymous access takes over', () async {
    final client = KnmiApiClient(
      httpClient: MockClient(
        (request) async => request.headers['Authorization'] == 'good' ||
                request.url.host.startsWith('anonymous')
            ? http.Response('ok', 200)
            : http.Response('{"error": "disallowed"}', 403),
      ),
    );
    addTearDown(client.close);
    final uri = Uri.parse('https://api.dataplatform.knmi.nl/wms');
    expect(await client.acceptsKey(uri, 'bad'), isFalse);
    expect(await client.acceptsKey(uri, 'good'), isTrue);
    final result = await client.get(uri, headers: {'Authorization': 'bad'});
    expect(result, isA<KnmiSuccess>());
  });

  test('knows when the free limit is used up', () async {
    var isUsedUp = true;
    final client = KnmiApiClient(
      httpClient: MockClient(
        (_) async => isUsedUp
            ? http.Response('{"error": "Quota exceeded"}', 403)
            : http.Response('ok', 200),
      ),
    );
    addTearDown(client.close);
    final uri = Uri.parse('https://anonymous.api.dataplatform.knmi.nl/wms');
    await client.get(uri);
    expect(client.isOverQuota, isTrue);
    isUsedUp = false;
    client.resetFallback();
    await client.get(uri);
    expect(client.isOverQuota, isFalse);
  });
}
