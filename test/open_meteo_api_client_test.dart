import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_weather/data/services/open_meteo_api_client.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  group('OpenMeteoApiClient', () {
    test('fetchMinutely builds correct URL and returns decoded json', () async {
      late Uri requestedUri;
      final client = OpenMeteoApiClient(
        httpClient: MockClient((request) async {
          requestedUri = request.url;
          return http.Response(
            json.encode({
              'latitude': 52.0,
              'longitude': 5.0,
              'utc_offset_seconds': 3600,
              'current': {'temperature_2m': 15.0},
              'minutely_15': {'precipitation': [0.0, 0.5]},
            }),
            200,
          );
        }),
      );

      final result = await client.fetchMinutely(
        lat: 52.0,
        lon: 5.0,
        forecastSteps: 8,
      );

      expect(requestedUri.host, 'api.open-meteo.com');
      expect(requestedUri.path, '/v1/forecast');
      expect(requestedUri.queryParameters['latitude'], '52.00');
      expect(requestedUri.queryParameters['longitude'], '5.00');
      expect(requestedUri.queryParameters['forecast_minutely_15'], '8');
      expect(result['latitude'], 52.0);
      expect((result['minutely_15'] as Map)['precipitation'], [0.0, 0.5]);
    });

    test('fetchHourly builds correct URL and returns decoded json', () async {
      late Uri requestedUri;
      final client = OpenMeteoApiClient(
        httpClient: MockClient((request) async {
          requestedUri = request.url;
          return http.Response(
            json.encode({
              'hourly': {'temperature_2m': [15.0, 16.0]},
            }),
            200,
          );
        }),
      );

      final result = await client.fetchHourly(lat: 52.0, lon: 5.0);

      expect(requestedUri.host, 'api.open-meteo.com');
      expect(requestedUri.path, '/v1/forecast');
      expect(requestedUri.queryParameters['hourly'], contains('temperature_2m'));
      expect(requestedUri.queryParameters['forecast_days'], '14');
      expect((result['hourly'] as Map)['temperature_2m'], [15.0, 16.0]);
    });

    test('fetchDaily builds correct URL and returns decoded json', () async {
      late Uri requestedUri;
      final client = OpenMeteoApiClient(
        httpClient: MockClient((request) async {
          requestedUri = request.url;
          return http.Response(
            json.encode({
              'daily': {'temperature_2m_max': [20.0]},
            }),
            200,
          );
        }),
      );

      final result = await client.fetchDaily(lat: 52.0, lon: 5.0);

      expect(requestedUri.host, 'api.open-meteo.com');
      expect(requestedUri.path, '/v1/forecast');
      expect(requestedUri.queryParameters['daily'], contains('temperature_2m_max'));
      expect((result['daily'] as Map)['temperature_2m_max'], [20.0]);
    });

    test('fetchAirQuality builds correct URL and returns decoded json', () async {
      late Uri requestedUri;
      final client = OpenMeteoApiClient(
        httpClient: MockClient((request) async {
          requestedUri = request.url;
          return http.Response(
            json.encode({
              'current': {'european_aqi': 25},
            }),
            200,
          );
        }),
      );

      final result = await client.fetchAirQuality(lat: 52.0, lon: 5.0);

      expect(requestedUri.host, 'air-quality-api.open-meteo.com');
      expect(requestedUri.path, '/v1/air-quality');
      expect((result['current'] as Map)['european_aqi'], 25);
    });

    test('throws Exception on non-200 HTTP response', () async {
      final client = OpenMeteoApiClient(
        httpClient: MockClient((request) async {
          return http.Response('Service Unavailable', 503);
        }),
      );

      expect(
        () => client.fetchDaily(lat: 52.0, lon: 5.0),
        throwsA(isA<Exception>()),
      );
    });

    test('throws TimeoutException when request times out', () async {
      final client = OpenMeteoApiClient(
        httpClient: MockClient((request) async {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          return http.Response('{}', 200);
        }),
        timeout: const Duration(milliseconds: 5),
      );

      expect(
        () => client.fetchDaily(lat: 52.0, lon: 5.0),
        throwsA(isA<TimeoutException>()),
      );
    });
  });
}
