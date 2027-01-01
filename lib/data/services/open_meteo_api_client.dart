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
  static const String _geocodingHost = 'geocoding-api.open-meteo.com';

  final http.Client _http;
  final Duration timeout;

  /// Fetches raw minutely-15 precipitation forecast data.
  Future<Map<String, dynamic>> fetchMinutely({
    required double lat,
    required double lon,
    required int forecastSteps,
  }) async {
    final params = <String, String>{
      'latitude': _coordinate(lat),
      'longitude': _coordinate(lon),
      'current':
          'temperature_2m,apparent_temperature,relative_humidity_2m,precipitation,'
          'weather_code,wind_speed_10m,wind_direction_10m,wind_gusts_10m,'
          'is_day,uv_index',
      'minutely_15': 'precipitation,snowfall,weather_code',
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
        'latitude': _coordinate(lat),
        'longitude': _coordinate(lon),
        'hourly':
            'temperature_2m,apparent_temperature,precipitation,'
            'precipitation_probability,weather_code,is_day',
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
        'latitude': _coordinate(lat),
        'longitude': _coordinate(lon),
        'daily':
            'weather_code,temperature_2m_max,temperature_2m_min,precipitation_sum,'
            'precipitation_probability_max,sunrise,sunset,uv_index_max,'
            'relative_humidity_2m_mean,wind_speed_10m_max,wind_gusts_10m_max,'
            'wind_direction_10m_dominant',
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
        'latitude': _coordinate(lat),
        'longitude': _coordinate(lon),
        'current': 'european_aqi,pm2_5,ozone',
        'timezone': 'auto',
      }),
      failure: 'air quality unavailable',
    );
  }

  /// Finds places whose name starts with or matches [query], best first, with
  /// names in [language] (`nl`).
  Future<Map<String, dynamic>> searchPlaces({
    required String query,
    required String language,
  }) {
    return _getJson(
      Uri.https(_geocodingHost, '/v1/search', {
        'name': query,
        'count': '10',
        'language': language,
        'format': 'json',
      }),
      failure: 'Failed to search places',
    );
  }

  /// About 1 km precise, which is finer than the weather model. The service
  /// needs no exact position of the user.
  static String _coordinate(double degrees) => degrees.toStringAsFixed(2);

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
