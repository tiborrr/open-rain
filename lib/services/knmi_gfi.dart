import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../domain/models/weather_models.dart';

/// Pure helpers for parsing KNMI WMS `GetFeatureInfo` responses.
abstract final class KnmiGfi {
  KnmiGfi._();

  /// Decodes the JSON GFI body. Returns `null` for non-JSON responses
  /// (typically WMS `<ServiceException>` XML), so callers can skip the chunk
  /// without crashing the dashboard.
  static dynamic decodeBody(http.Response response) {
    final contentType = response.headers['content-type'] ?? '';
    if (contentType.toLowerCase().contains('json')) {
      return json.decode(response.body);
    }
    if (response.body.startsWith('<?xml') ||
        response.body.contains('<ServiceException>')) {
      debugPrint('KNMI WMS GFI returned XML: ${response.body}');
    }
    return null;
  }

  /// Heavier rain than this does not exist: the answer is wrong.
  static const double _maxMmPerHour = 400;

  /// Converts `[{"data": {nowcast: {time: value}}}, ...]` into one
  /// [MinutelyForecast]. Returns `null` when a value is unusable or there are
  /// none.
  ///
  /// The `precipitation_nowcast` values are already mm/h: the dataset holds
  /// mm per 5 minutes, and KNMI's WMS multiplies them by 12 (it reports
  /// `"units": "mm/hr"`).
  static MinutelyForecast? parseSeries(dynamic data) {
    if (data is! List) return null;
    final values = <String, double>{};
    for (final part in data) {
      if (part case {'data': final Map<dynamic, dynamic> nowcasts}) {
        if (nowcasts.values.firstOrNull case final Map<dynamic, dynamic> part) {
          for (final MapEntry(:key, :value) in part.entries) {
            values['$key'] = double.tryParse('$value') ?? -1;
          }
        }
      }
    }
    if (values.isEmpty) return null;
    // `-0.0`, which KNMI sends, is fine.
    if (!values.values.every((v) => v >= 0 && v < _maxMmPerHour)) {
      debugPrint('KNMI WMS GFI: unusable values $values');
      return null;
    }
    final times = values.keys.toList()..sort();
    return MinutelyForecast(
      times: [for (final t in times) DateTime.parse(t)],
      precipitation: [for (final t in times) values[t]!],
    );
  }
}
