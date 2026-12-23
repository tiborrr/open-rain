import 'dart:convert';
import 'dart:io' show zlib;
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/widgets.dart' show BuildContext, Widget, debugPrint;
import 'package:flutter_weather/main.dart';
import 'package:flutter_weather/utils/png_palette.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// The real app, except that [weather] answers its requests to Open-Meteo and
/// KNMI. The background map stays live: MapLibre does its own requests.
class CannedApp extends MyApp {
  const CannedApp(
    this.weather, {
    super.key,
    required super.rainNotifications,
    super.persistedKnmiApiKey,
  });

  final CannedWeather weather;

  /// The services take their `http.Client` here. Around `pumpWidget` this would
  /// not work on a device, where the build happens later, in a frame.
  @override
  Widget build(BuildContext context) =>
      http.runWithClient(() => super.build(context), weather._client);
}

/// Weather the app can be shown without the live services, so a screen looks
/// the same whatever the weather is and whether or not KNMI has quota left.
enum CannedWeather {
  /// Rain from 20 minutes from now, on the radar too.
  rain,
  dry,

  /// Rain from Open-Meteo, but KNMI refuses every request.
  radarQuota,

  /// Nothing answers.
  offline;

  http.Client _client() => MockClient((request) async {
    final url = request.url;
    if (this == offline) throw http.ClientException('offline', url);
    if (url.host.startsWith('geocoding-api')) return _places(url);
    if (url.host.endsWith('open-meteo.com')) return _openMeteo(url);
    if (url.host.endsWith('dataplatform.knmi.nl')) return _knmi(url);
    return http.Response('No canned answer for $url', 404);
  });

  /// mm/h at [time].
  double _rainAt(DateTime time) {
    if (this == dry) return 0;
    return _RainBand.overUtrecht(
      time.difference(DateTime.now().toUtc()).inMinutes.toDouble(),
    );
  }

  /// Any search finds one place of that name, where Groningen is.
  http.Response _places(Uri url) => http.Response(
    json.encode({
      'results': [
        {
          'name': url.queryParameters['name'],
          'admin1': 'Groningen',
          'country': 'Netherlands',
          'latitude': 53.21917,
          'longitude': 6.56667,
        },
      ],
    }),
    200,
  );

  // Open-Meteo: answers with exactly the variables that were asked for.

  http.Response _openMeteo(Uri url) {
    final query = url.queryParameters;
    const offset = Duration(hours: 1);
    final now = DateTime.now().toUtc();
    final local = now.add(offset);
    final hour = DateTime.utc(local.year, local.month, local.day);
    final quarter = local.subtract(Duration(minutes: local.minute % 15));
    final days = int.parse(query['forecast_days'] ?? '7');

    String minute(DateTime t) => t.toIso8601String().substring(0, 16);
    final series = <String, (List<DateTime>, String Function(DateTime))>{
      'minutely_15': (
        [
          for (
            var i = -int.parse(query['past_minutely_15'] ?? '0');
            i < int.parse(query['forecast_minutely_15'] ?? '96');
            i++
          )
            quarter.add(Duration(minutes: 15 * i)),
        ],
        minute,
      ),
      'hourly': (
        [for (var i = 0; i < 24 * days; i++) hour.add(Duration(hours: i))],
        minute,
      ),
      'daily': (
        [for (var i = 0; i < days; i++) hour.add(Duration(days: i))],
        (t) => t.toIso8601String().substring(0, 10),
      ),
    };

    final body = <String, dynamic>{
      'latitude': double.parse(query['latitude']!),
      'longitude': double.parse(query['longitude']!),
      'utc_offset_seconds': offset.inSeconds,
      'timezone': 'Europe/Amsterdam',
    };
    try {
      if (query['current'] case final names?) {
        body['current'] = {
          'time': minute(quarter),
          for (final name in names.split(',')) name: _value(name, now, 0),
        };
      }
      for (final MapEntry(key: name, value: (times, format))
          in series.entries) {
        if (query[name] case final variables?) {
          body[name] = {
            'time': times.map(format).toList(),
            for (final variable in variables.split(','))
              variable: [
                for (final (i, t) in times.indexed)
                  _value(variable, t.subtract(offset), i),
              ],
          };
        }
      }
    } on ArgumentError catch (e) {
      debugPrint('$e'); // the app only reports the status
      return http.Response('$e', 400);
    }
    return http.Response(json.encode(body), 200);
  }

  num _value(String variable, DateTime utc, int i) => switch (variable) {
    'temperature_2m' => 8 + 3 * math.sin((utc.hour - 8) * math.pi / 12),
    'apparent_temperature' => 5,
    'temperature_2m_max' => 11 - i % 4,
    'temperature_2m_min' => 4 - i % 5,
    'relative_humidity_2m' => 81,
    'weather_code' => this == dry ? i % 4 : const [3, 61, 63, 2][i % 4],
    'wind_speed_10m' => 18,
    'wind_gusts_10m' => 34,
    // Per 15 minutes.
    'precipitation' => _rainAt(utc) / 4,
    'precipitation_probability' ||
    'precipitation_probability_max' => this == dry ? 0 : 70 - i % 6 * 10,
    'precipitation_sum' => this == dry ? 0 : i % 4 * 1.7,
    'snowfall' || 'snowfall_sum' => 0,
    'is_day' => utc.hour >= 7 && utc.hour < 16 ? 1 : 0,
    'european_aqi' => 32,
    'pm2_5' => 8.4,
    'ozone' => 51,
    // Not a silent zero: the screen would look right with wrong data.
    _ => throw ArgumentError('Add $variable to test/support/canned_weather.dart'),
  };

  // KNMI's radar server.

  static const _step = Duration(minutes: 5);

  Future<http.Response> _knmi(Uri url) async {
    if (this == radarQuota) {
      return http.Response('{"error":"Quota exceeded"}', 403);
    }
    // The app sends WMS parameters in both upper and lower case.
    final query = {
      for (final MapEntry(:key, :value) in url.queryParameters.entries)
        key.toLowerCase(): value,
    };
    switch (query['request']?.toLowerCase()) {
      case 'getcapabilities':
        final now = DateTime.now().toUtc();
        final last = DateTime.fromMillisecondsSinceEpoch(
          now.millisecondsSinceEpoch ~/
              _step.inMilliseconds *
              _step.inMilliseconds,
          isUtc: true,
        );
        String time(Duration d) => _wmsTime(last.add(d));
        return http.Response(
          '<WMS_Capabilities><Capability><Layer>'
          '<Name>precipitation_nowcast</Name><Dimension name="time">'
          '${time(const Duration(hours: -3))}/${time(const Duration(hours: 2))}/PT5M'
          '</Dimension></Layer></Capability></WMS_Capabilities>',
          200,
        );
      case 'getfeatureinfo':
        return http.Response(
          json.encode([
            {
              'data': {
                query['dim_reference_time']: {
                  for (final time in query['time']!.split(','))
                    time: _rainAt(DateTime.parse(time)).toStringAsFixed(6),
                },
              },
            },
          ]),
          200,
          headers: {'content-type': 'application/json'},
        );
      case 'getmap':
        return http.Response.bytes(await _tile(query), 200);
    }
    return http.Response('No canned answer for $url', 404);
  }

  /// The image of when it rains over Utrecht.
  Future<Uint8List> radarImage() async => Uint8List.fromList(
    await _tile({
      'bbox': '400000,6600000,700000,7000000',
      'width': '300',
      'height': '400',
      'time': _wmsTime(DateTime.now().toUtc().add(const Duration(minutes: 50))),
    }),
  );

  static String _wmsTime(DateTime t) => '${t.toIso8601String().substring(0, 19)}Z';

  /// A rain band that crosses the Netherlands from the west and is over Utrecht
  /// when the rain series says so.
  Future<List<int>> _tile(Map<String, String> query) async {
    final [west, south, east, north] = query['bbox']!
        .split(',')
        .map(double.parse)
        .toList();
    final width = int.parse(query['width']!);
    final height = int.parse(query['height']!);
    // An image with a palette, like KNMI's, in KNMI's own colours: nothing and
    // from 0.1, 0.3, 1, 3 and 10 mm/h.
    const colors = [0x000000, 0xFFFFFF, 0xAAAAAA, 0x555555, 0xFF8080, 0xFF0000];
    final pixels = Uint8List(height * (width + 1));
    if (this != dry) {
      final minutes = DateTime.parse(
        query['time']!,
      ).difference(DateTime.now().toUtc()).inMinutes;
      for (var row = 0; row < height; row++) {
        final y = north - (row + 0.5) * (north - south) / height;
        for (var column = 0; column < width; column++) {
          final x = west + (column + 0.5) * (east - west) / width;
          pixels[row * (width + 1) + 1 + column] = _RainBand.levelAt(
            x - minutes * _RainBand.metresPerMinute,
            y,
          );
        }
      }
    }
    return [
      ...const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A],
      ..._chunk('IHDR', [..._int32(width), ..._int32(height), 8, 3, 0, 0, 0]),
      ..._chunk('PLTE', [
        for (final c in colors) ...[c >> 16, c >> 8 & 0xFF, c & 0xFF],
      ]),
      ..._chunk('tRNS', [0, 255, 255, 255, 255, 255]),
      ..._chunk('IDAT', zlib.encode(pixels)),
      ..._chunk('IEND', []),
    ];
  }

  static List<int> _int32(int value) =>
      Uint8List(4)..buffer.asByteData().setUint32(0, value);

  static List<int> _chunk(String type, List<int> content) {
    final body = Uint8List.fromList([...type.codeUnits, ...content]);
    return [..._int32(content.length), ...body, ..._int32(pngChecksum(body))];
  }
}

/// The rain on the canned radar at this moment, with the ragged edges and heavy
/// cores of a real rain band. Other moments show the same rain, moved.
abstract final class _RainBand {
  static const metresPerMinute = 1200.0;

  // Web Mercator metres.
  static const _utrechtX = 570000.0;
  static const _utrechtY = 6816000.0;

  /// The radar measures squares of 1 km.
  static const _cell = 1600.0;

  static final _levels = <(int, int), int>{};

  /// mm/h over Utrecht, [minutes] from now.
  static double overUtrecht(double minutes) => minutes < 20 || minutes > 80
      ? 0
      : 4 * math.sin(math.pi * (minutes - 20) / 60);

  /// Which of KNMI's intensities it is at a point now. 0 is dry.
  static int levelAt(double x, double y) {
    final cell = ((x / _cell).floor(), (y / _cell).floor());
    return _levels[cell] ??= const [0.1, 0.3, 1.0, 3.0, 10.0]
        .where((from) => _rain(cell.$1 * _cell, cell.$2 * _cell) >= from)
        .length;
  }

  static double _rain(double x, double y) {
    final north = y - _utrechtY;
    // On Utrecht's own latitude the rain is exactly what the series says.
    final free = 1 - math.exp(-math.pow(north / 14000, 2));
    // The band leans over, and its edges wander.
    final edge = 45 * (_noise(x / 70000, y / 70000) - 0.5) * free;
    final minutes = (_utrechtX - x - north * 0.35) / metresPerMinute + edge;
    final cores = math.pow(2 * _noise(x / 22000 + 40, y / 22000), 2.6);
    final band = overUtrecht(minutes) * (1 + (cores - 1) * free);
    // Loose showers around the band.
    final shower = 9 * (_noise(x / 42000 + 90, y / 42000 + 7) - 0.66) * free;
    return math.max(band, shower);
  }

  /// Smooth noise from 0 to 1, in three octaves.
  static double _noise(double x, double y) =>
      (4 * _octave(x, y) + 2 * _octave(2 * x, 2 * y) + _octave(4 * x, 4 * y)) /
      7;

  static double _octave(double x, double y) {
    final column = x.floor();
    final row = y.floor();
    double smooth(double t) => t * t * (3 - 2 * t);
    final right = smooth(x - column);
    final up = smooth(y - row);
    double at(int i, int j) {
      final n = math.sin(i * 127.1 + j * 311.7) * 43758.5453;
      return n - n.floor();
    }

    return (at(column, row) * (1 - right) + at(column + 1, row) * right) *
            (1 - up) +
        (at(column, row + 1) * (1 - right) + at(column + 1, row + 1) * right) *
            up;
  }
}
