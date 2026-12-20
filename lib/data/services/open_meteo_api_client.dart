import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// Raw HTTP client for Open-Meteo endpoints.
///
/// Stateless and does not cache; callers (repositories/providers) are
/// responsible for caching, parsing into domain models, and fault tolerance.
class OpenMeteoApiClient {
  OpenMeteoApiClient({
    http.Client? httpClient,
    this.timeout = const Duration(seconds: 10),
  }) : _http = httpClient ?? http.Client();

  static const String _host = 'api.open-meteo.com';
  static const String _airQualityHost = 'air-quality-api.open-meteo.com';

  final http.Client _http;
  final Duration timeout;

  /// Fetches raw minutely-15 precipitation forecast data.
  Future<Map<String, dynamic>> fetchMinutely({
    required double lat,
    required double lon,
    required int forecastSteps,
  }) async {
    final params = <String, String>{
      'latitude': lat.toString(),
      'longitude': lon.toString(),
      'current':
          'temperature_2m,relative_humidity_2m,precipitation,weather_code,wind_gusts_10m',
      'minutely_15': 'precipitation',
      'timezone': 'auto',
      'past_minutely_15': '0',
      'forecast_minutely_15': forecastSteps.toString(),
    };

    return _getJson(
      Uri.https(_host, '/v1/forecast', params),
      failure: 'Failed to load minutely weather data',
    );
  }

  /// Fetches raw hourly forecast data (up to 14 days).
  Future<Map<String, dynamic>> fetchHourly({
    required double lat,
    required double lon,
  }) async {
    return _getJson(
      Uri.https(_host, '/v1/forecast', {
        'latitude': lat.toString(),
        'longitude': lon.toString(),
        'hourly':
            'temperature_2m,precipitation_probability,weather_code,wind_gusts_10m',
        'timezone': 'auto',
        'forecast_days': '14',
      }),
      failure: 'Failed to load hourly weather data',
    );
  }

  /// Fetches raw daily forecast data (up to 14 days).
  Future<Map<String, dynamic>> fetchDaily({
    required double lat,
    required double lon,
  }) async {
    return _getJson(
      Uri.https(_host, '/v1/forecast', {
        'latitude': lat.toString(),
        'longitude': lon.toString(),
        'daily':
            'weather_code,temperature_2m_max,temperature_2m_min,precipitation_sum',
        'timezone': 'auto',
        'forecast_days': '14',
      }),
      failure: 'Failed to load daily weather data',
    );
  }

  /// Fetches raw current air quality data.
  Future<Map<String, dynamic>> fetchAirQuality({
    required double lat,
    required double lon,
  }) async {
    return _getJson(
      Uri.https(_airQualityHost, '/v1/air-quality', {
        'latitude': lat.toString(),
        'longitude': lon.toString(),
        'current': 'european_aqi,pm2_5,ozone',
        'timezone': 'auto',
      }),
      failure: 'air quality unavailable',
    );
  }

  /// Closes the underlying HTTP client.
  void close() {
    _http.close();
  }

  Future<Map<String, dynamic>> _getJson(Uri uri, {required String failure}) async {
    final response = await _http.get(
      uri,
      headers: const {'Accept': 'application/json'},
    ).timeout(
      timeout,
      onTimeout: () => throw TimeoutException('$failure (timeout after ${timeout.inSeconds}s)'),
    );
    if (response.statusCode != 200) {
      throw Exception('$failure (${response.statusCode})');
    }
    return Map<String, dynamic>.from(json.decode(response.body) as Map);
  }
}
