import '../domain/models/knmi_warning.dart';

/// Source of official KNMI weather warnings for a geographic coordinate.
abstract class WeatherWarningsProvider {
  /// Fetches active and upcoming KNMI warnings for ([lat], [lon]).
  ///
  /// Best-effort: implementations return an empty list when outside coverage or
  /// when the remote feed cannot be reached.
  Future<List<KnmiWarning>> fetchWarnings({
    required double lat,
    required double lon,
    bool forceRefresh = false,
  });

  /// Returns cached warnings for ([lat], [lon]) without touching the network.
  Future<List<KnmiWarning>> lastWarnings({
    required double lat,
    required double lon,
  }) async => const [];
}
