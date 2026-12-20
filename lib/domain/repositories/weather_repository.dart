import '../../utils/result.dart';
import '../models/weather_models.dart';

/// Repository interface for fetching current weather, forecasts, and minutely precipitation data.
abstract class WeatherRepository {
  /// Fetches complete weather data stream (with SWR caching if supported).
  Stream<Result<WeatherData>> fetchWeather({
    required double lat,
    required double lon,
    DateTime? startTime,
    DateTime? endTime,
    bool forceRefresh = false,
  });

  /// Fetches 15-minute resolution precipitation forecast data for [lat]/[lon].
  ///
  /// Used by background rain alert checkers or progressive precipitation nowcasts.
  /// When [useCache] is false, bypasses any in-memory cached responses.
  Future<Result<MinutelyForecast>> fetchMinutelyForecast({
    required double lat,
    required double lon,
    int forecastSteps = 8,
    bool useCache = true,
  });
}
