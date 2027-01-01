import 'dart:async';
import 'dart:convert';
import 'dart:io' show HttpDate, ZLibCodec;
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_weather/constants/knmi_radar_constants.dart';
import 'package:flutter_weather/utils/png_palette.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'canned_places.dart';
import 'canned_weather.dart';

/// Open-Meteo and KNMI, with [weather] that starts now and then moves on.
///
/// Give [client] to anything that takes an `http.Client`. A request that the
/// real services would refuse is refused here too, and one that this server does
/// not know fails with what to add, so a wrong request never looks like good
/// weather.
class CannedServer {
  CannedServer(this.weather, {DateTime Function()? now})
    : _clock = now ?? (() => clock.now()) {
    _start = _now;
  }

  /// The only key that KNMI accepts here.
  static const validKnmiKey = 'canned-knmi-key';

  final CannedWeather weather;

  /// The current time; only tests of the dataset set it.
  final DateTime Function() _clock;
  late final DateTime _start;

  DateTime get _now => _clock().toUtc();
  double _minutes(DateTime time) =>
      time.difference(_start).inMilliseconds / Duration.millisecondsPerMinute;

  http.Client client() => MockClient((request) async {
    final url = request.url;
    if (weather.fault == CannedFault.offline) {
      throw http.ClientException('offline', url);
    }
    try {
      return switch ((url.host, url.path)) {
        ('geocoding-api.open-meteo.com', '/v1/search') => _places(url),
        ('api.open-meteo.com', '/v1/forecast') => _forecast(url),
        ('air-quality-api.open-meteo.com', '/v1/air-quality') => _air(url),
        (
          'api.dataplatform.knmi.nl' || 'anonymous.api.dataplatform.knmi.nl',
          '/wms/adaguc-server',
        ) =>
          await _knmi(request),
        ('feeds.meteoalarm.org', '/feeds/meteoalarm-legacy-atom-netherlands') =>
          _meteoAlarmFeed(uk: false),
        (
          'feeds.meteoalarm.org',
          '/feeds/meteoalarm-legacy-atom-united-kingdom',
        ) =>
          _meteoAlarmFeed(uk: true),
        ('feeds.meteoalarm.org', final path)
            when path.startsWith('/api/v1/warnings/feeds-netherlands/') =>
          _meteoAlarmCap(path, uk: false),
        ('feeds.meteoalarm.org', final path)
            when path.startsWith('/api/v1/warnings/feeds-united-kingdom/') =>
          _meteoAlarmCap(path, uk: true),
        ('open-rain.casteleijn.com', '/radar/uk/frames.json') =>
          await _operaFrames(),
        ('open-rain.casteleijn.com', final path)
            when path.startsWith('/radar/uk/') && path.endsWith('.png') =>
          await _operaPng(path),
        _ => throw _BadRequest('No canned answer for $url'),
      };
    } on _BadRequest catch (e) {
      debugPrint('$e'); // the app only reports the status
      return http.Response('$e', 400);
    }
  });

  static http.Response _json(Object body) => http.Response(
    json.encode(body),
    200,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );

  // The rain, which everything else follows from.

  late final _band = _RainBand(weather);

  /// mm/h at a point of the map, in Web Mercator metres.
  double _radarRate(double x, double y, DateTime time) =>
      _band.rate(x - _minutes(time) * _RainBand.metresPerMinute, y);

  /// mm/h as Open-Meteo's model sees it.
  double _modelRate(_Place place, DateTime time) {
    final minutes = _minutes(time);
    final later = weather.later.fold(0.0, (sum, front) {
      final (from, hours, peak) = front;
      return sum + _wave(minutes, from * 60, (from + hours) * 60, peak);
    });
    // Further ahead than this the map's rain has nothing to do with the place.
    if (!weather.modelSeesRain || minutes.abs() > 240) return later;
    return later +
        (place.onRadar
            ? _radarRate(place.x, place.y, time)
            : _band.overUtrecht(minutes));
  }

  /// The mm that fall in the [length] before [end].
  double _amount(_Place place, DateTime end, Duration length) {
    const step = 5;
    final steps = length.inMinutes ~/ step;
    var sum = 0.0;
    for (var i = 0; i < steps; i++) {
      sum += _modelRate(
        place,
        end.subtract(Duration(seconds: (i * step * 60 + step * 30))),
      );
    }
    return sum * step / 60;
  }

  // Open-Meteo: answers with exactly the variables that were asked for.

  static double _round(double value, [int digits = 1]) {
    final factor = math.pow(10, digits);
    return (value * factor).round() / factor;
  }

  static String _isoMinute(DateTime t) => t.toIso8601String().substring(0, 16);

  _Place _place(Map<String, String> query) {
    final lat = double.tryParse(query['latitude'] ?? '');
    final lon = double.tryParse(query['longitude'] ?? '');
    if (lat == null || lon == null || lat.abs() > 90 || lon.abs() > 180) {
      throw _BadRequest('Latitude and longitude must be in range: $query');
    }
    if (query['timezone'] != 'auto') {
      throw _BadRequest('Only timezone=auto has a canned answer');
    }
    final nearest = cannedPlaces.reduce(
      (a, b) => _distance(a, lat, lon) <= _distance(b, lat, lon) ? a : b,
    );
    return _Place(lat, lon, nearest.timezone);
  }

  static double _distance(CannedPlace place, double lat, double lon) {
    const radians = math.pi / 180;
    return math.acos(
      (math.sin(place.lat * radians) * math.sin(lat * radians) +
              math.cos(place.lat * radians) *
                  math.cos(lat * radians) *
                  math.cos((place.lon - lon) * radians))
          .clamp(-1.0, 1.0),
    );
  }

  static int _count(Map<String, String> query, String name, int otherwise) {
    final text = query[name];
    if (text == null) return otherwise;
    final count = int.tryParse(text);
    const most = {
      'forecast_days': 16,
      'forecast_minutely_15': 16 * 96,
      'past_minutely_15': 92 * 96,
    };
    if (count == null || count < 0 || count > most[name]!) {
      throw _BadRequest('$name=$text is not from 0 to ${most[name]}');
    }
    return count;
  }

  static void _onlyKnown(Map<String, String> query, Set<String> known) {
    final unknown = query.keys.toSet().difference(known);
    if (unknown.isNotEmpty) {
      throw _BadRequest(
        'Add the parameters $unknown to test/support/canned_server.dart',
      );
    }
  }

  static Never _unknown(String variable) => throw _BadRequest(
    // Not a silent zero: the screen would look right with wrong data.
    'Add $variable to test/support/canned_server.dart',
  );

  Map<String, dynamic> _body(_Place place, Duration offset) => {
    // The middle of the model's grid cell, never the place that was asked for.
    'latitude': _round((place.lat / 0.02).round() * 0.02 + 0.003, 3),
    'longitude': _round((place.lon / 0.03).round() * 0.03 + 0.003, 3),
    'generationtime_ms': 0.18,
    'utc_offset_seconds': offset.inSeconds,
    'timezone': place.timezone,
    'elevation': 12.0,
  };

  http.Response _forecast(Uri url) {
    final query = url.queryParameters;
    _onlyKnown(query, const {
      'latitude',
      'longitude',
      'timezone',
      'current',
      'minutely_15',
      'hourly',
      'daily',
      'forecast_days',
      'past_minutely_15',
      'forecast_minutely_15',
    });
    final place = _place(query);
    final now = _now;
    final offset = utcOffsetOf(place.timezone, now);
    final local = now.add(offset);
    final midnight = DateTime.utc(local.year, local.month, local.day);
    final quarter = DateTime.utc(
      local.year,
      local.month,
      local.day,
      local.hour,
      local.minute ~/ 15 * 15,
    );
    final days = _count(query, 'forecast_days', 7);
    final body = _body(place, offset);

    if (query['current'] case final variables?) {
      body['current'] = {
        'time': _isoMinute(quarter),
        'interval': 900,
        for (final name in variables.split(','))
          name: _current(name, place, quarter.subtract(offset)),
      };
    }
    Map<String, dynamic> block(
      String variables,
      Iterable<DateTime> times,
      Object? Function(String variable, DateTime local) value, {
      bool isDaily = false,
    }) => {
      'time': [
        for (final t in times) _isoMinute(t).substring(0, isDaily ? 10 : 16),
      ],
      for (final name in variables.split(','))
        name: [for (final t in times) value(name, t)],
    };
    if (query['minutely_15'] case final variables?) {
      if (!query.containsKey('past_minutely_15') &&
          !query.containsKey('forecast_minutely_15')) {
        throw _BadRequest('Without a count, minutely_15 starts at midnight');
      }
      final past = _count(query, 'past_minutely_15', 0);
      final next = _count(query, 'forecast_minutely_15', 96 * days);
      body['minutely_15'] = block(
        variables,
        [
          for (var i = -past; i < next; i++)
            quarter.add(Duration(minutes: 15 * i)),
        ],
        (name, t) =>
            _step(name, place, t.subtract(offset), const Duration(minutes: 15)),
      );
    }
    if (query['hourly'] case final variables?) {
      body['hourly'] = block(
        variables,
        [for (var i = 0; i < 24 * days; i++) midnight.add(Duration(hours: i))],
        (name, t) =>
            _step(name, place, t.subtract(offset), const Duration(hours: 1)),
      );
    }
    if (query['daily'] case final variables?) {
      body['daily'] = block(
        variables,
        [for (var i = 0; i < days; i++) midnight.add(Duration(days: i))],
        (name, t) => _day(name, place, t.subtract(offset)),
        isDaily: true,
      );
    }
    return _json(body);
  }

  num _current(String variable, _Place place, DateTime utc) =>
      switch (variable) {
        'relative_humidity_2m' => weather.humidity,
        'wind_speed_10m' => weather.windSpeed,
        'wind_gusts_10m' => weather.windGust,
        'wind_direction_10m' => 222,
        'uv_index' => _uvIndex(place, utc),
        _ => _step(variable, place, utc, const Duration(minutes: 15))!,
      };

  /// Open-Meteo gives amounts, and the weather code with them, for the [length]
  /// that ends at [utc].
  num? _step(String variable, _Place place, DateTime utc, Duration length) =>
      switch (variable) {
        'temperature_2m' => _round(_temperature(place, utc)),
        'apparent_temperature' => _round(_feelsLike(_temperature(place, utc))),
        'precipitation' =>
          _isGap(utc) ? null : _round(_amount(place, utc, length), 2),
        // In cm, of which 7 are 10 mm of water.
        'snowfall' =>
          weather.fallsAs == CannedFall.snow
              ? _round(_amount(place, utc, length) * 0.7, 2)
              : 0.0,
        'weather_code' => _code(place, utc, length),
        'precipitation_probability' => _isGap(utc) ? null : _chance(place, utc),
        'is_day' => _isDay(place, utc) ? 1 : 0,
        _ => _unknown(variable),
      };

  /// A day is what its hours add up to, from [start], its midnight.
  Object? _day(String variable, _Place place, DateTime start) {
    const hour = Duration(hours: 1);
    Iterable<num> hours(String name, {int first = 0}) => [
      for (var i = first; i < first + 24; i++)
        ?_step(name, place, start.add(hour * i), hour),
    ];
    if (_isGap(start) && variable.startsWith('precipitation')) return null;
    return switch (variable) {
      'temperature_2m_max' => hours('temperature_2m').reduce(math.max),
      'temperature_2m_min' => hours('temperature_2m').reduce(math.min),
      // The first amount of the day ends at 1:00.
      'precipitation_sum' => _round(
        hours('precipitation', first: 1).fold(0.0, (a, b) => a + b),
        2,
      ),
      'snowfall_sum' => _round(
        hours('snowfall', first: 1).fold(0.0, (a, b) => a + b),
        2,
      ),
      'weather_code' => hours('weather_code', first: 1).reduce(math.max),
      'precipitation_probability_max' => hours(
        'precipitation_probability',
        first: 1,
      ).fold<num>(0, math.max),
      'sunrise' || 'sunset' => _sunTime(place, start, variable),
      'uv_index_max' => [
        for (var i = 0; i < 24; i++) _uvIndex(place, start.add(hour * i)),
      ].reduce(math.max),
      'relative_humidity_2m_mean' => weather.humidity,
      'wind_speed_10m_max' => weather.windSpeed,
      'wind_gusts_10m_max' => weather.windGust,
      'wind_direction_10m_dominant' => 222,
      _ => _unknown(variable),
    };
  }

  bool _isGap(DateTime utc) =>
      weather.fault == CannedFault.gaps &&
      utc.difference(_start) > const Duration(days: 10);

  double _temperature(_Place place, DateTime utc) {
    final minutes = _minutes(utc);
    // Hours after the hottest moment, by the sun.
    final hours = weather.isHottestNow
        ? minutes / 60
        : utc.hour + utc.minute / 60 + place.lon / 15 - 15;
    return weather.temperature +
        weather.temperatureSwing * math.cos(hours * math.pi / 12) +
        // Not every day the same, and today as [CannedWeather] says.
        2 * math.sin(minutes / 1440 * 1.3);
  }

  /// Steadman's apparent temperature, which Open-Meteo also uses.
  double _feelsLike(double temperature) {
    final vapour =
        weather.humidity /
        100 *
        6.105 *
        math.exp(17.27 * temperature / (237.7 + temperature));
    return temperature + 0.33 * vapour - 0.7 * weather.windSpeed / 3.6 - 4;
  }

  int _code(_Place place, DateTime utc, Duration length) {
    final rate = _amount(place, utc, length) * 60 / length.inMinutes;
    if (rate >= 0.1) return weather.fallsAs.codeAt(rate);
    final hour = utc.millisecondsSinceEpoch ~/ Duration.millisecondsPerHour;
    return weather.sky[hour % weather.sky.length];
  }

  /// High when the model has rain, a little higher just before and after, and
  /// ever closer to the average the further away.
  int _chance(_Place place, DateTime utc) {
    const hour = Duration(hours: 1);
    final amount = _amount(place, utc, hour);
    final isNear = [
      utc.subtract(hour),
      utc.add(hour),
    ].any((t) => _amount(place, t, hour) >= 0.1);
    final now = amount >= 0.1
        ? 68 + math.min(29, amount * 9)
        : (isNear ? 27 : 4);
    final days = math.max(0, utc.difference(_start).inMinutes / 1440);
    final vague = math.min(0.7, days / 20);
    return (now + (40 - now) * vague).round();
  }

  /// Whether the sun is up.
  static bool _isDay(_Place place, DateTime utc) =>
      _sunHeight(place, utc) > math.sin(-0.833 * math.pi / 180);

  /// The first minute of the day from [start] with the sun up, or the first
  /// after that without it. Open-Meteo gives midnight twice when the sun does
  /// not rise, and midnight of this and the next day when it does not set.
  String _sunTime(_Place place, DateTime start, String variable) {
    const minutes = 24 * 60;
    bool isUp(int minute) =>
        _isDay(place, start.add(Duration(minutes: minute)));
    var minute = 0;
    while (minute < minutes && !isUp(minute)) {
      minute++;
    }
    if (minute == minutes) minute = 0;
    if (variable == 'sunset') {
      while (minute < minutes && isUp(minute)) {
        minute++;
      }
    }
    final offset = utcOffsetOf(place.timezone, _now);
    return _isoMinute(
      start.add(offset + Duration(minutes: minute)),
    ).substring(0, 16);
  }

  /// About 7 on a clear summer day in Utrecht, and less through clouds.
  double _uvIndex(_Place place, DateTime utc) {
    final height = math.max(0.0, _sunHeight(place, utc));
    final isClear = _code(place, utc, const Duration(hours: 1)) < 3;
    return _round(
      12 * math.pow(height, 2.4) * (isClear ? 1 : 0.4),
      2,
    ).toDouble();
  }

  /// The sine of how high the sun is.
  static double _sunHeight(_Place place, DateTime utc) {
    const radians = math.pi / 180;
    final day = utc.difference(DateTime.utc(utc.year)).inMinutes / 1440;
    final tilt = -23.44 * radians * math.cos(2 * math.pi * (day + 10) / 365.25);
    // The sun is up to 16 minutes ahead of or behind the clock.
    final b = 2 * math.pi * (day - 81) / 364;
    final equation =
        9.87 * math.sin(2 * b) - 7.53 * math.cos(b) - 1.5 * math.sin(b);
    final hours = utc.hour + (utc.minute + equation) / 60 + place.lon / 15 - 12;
    return math.sin(place.lat * radians) * math.sin(tilt) +
        math.cos(place.lat * radians) *
            math.cos(tilt) *
            math.cos(hours * 15 * radians);
  }

  http.Response _air(Uri url) {
    final query = url.queryParameters;
    _onlyKnown(query, const {'latitude', 'longitude', 'timezone', 'current'});
    if (weather.fault == CannedFault.gaps) {
      return http.Response('{"error":true,"reason":"Unavailable"}', 503);
    }
    final place = _place(query);
    final offset = utcOffsetOf(place.timezone, _now);
    final (aqi, pm25, ozone) = weather.airQuality;
    return _json({
      ..._body(place, offset),
      'current': {
        'time': '${_isoMinute(_now.add(offset)).substring(0, 13)}:00',
        'interval': 3600,
        for (final name in (query['current'] ?? '').split(','))
          name: switch (name) {
            'european_aqi' => aqi,
            'pm2_5' => pm25,
            'ozone' => ozone,
            _ => _unknown(name),
          },
      },
    });
  }

  /// Like the real search: from three letters the start of a name is enough,
  /// two must be the whole name, and without matches there is no `results`.
  http.Response _places(Uri url) {
    final query = url.queryParameters;
    _onlyKnown(query, const {'name', 'count', 'language', 'format'});
    String plain(String name) => name
        .toLowerCase()
        .replaceAll('’', "'")
        .replaceAll('ö', 'o')
        .replaceAll('ü', 'u')
        .replaceAll('í', 'i');
    final name = plain((query['name'] ?? '').trim());
    final language = query['language'] ?? 'en';
    final count = int.parse(query['count'] ?? '10');
    final found = [
      for (final place in cannedPlaces)
        if (name.length > 1 &&
            place.names.values.any((n) {
              final own = plain(n.$1);
              return name.length == 2 ? own == name : own.startsWith(name);
            }))
          place,
    ]..sort((a, b) => b.population.compareTo(a.population));
    return _json({
      if (found.isNotEmpty)
        'results': [
          for (final place in found.take(count))
            {
              'id': place.id,
              'name': (place.names[language] ?? place.names['en']!).$1,
              'latitude': place.lat,
              'longitude': place.lon,
              'country_code': place.country,
              'timezone': place.timezone,
              if (place.population > 0) 'population': place.population,
              'admin1': (place.names[language] ?? place.names['en']!).$2,
              'country': (place.names[language] ?? place.names['en']!).$3,
            },
        ],
      'generationtime_ms': 0.4,
    });
  }

  // MeteoAlarm Netherlands (KNMI) & United Kingdom (Met Office) CAP feeds.

  /// Polygon around Utrecht: includes Utrecht (52.09, 5.12), excludes Groningen.
  static const _utrechtPolygon =
      '51.90000,4.85000 51.90000,5.55000 52.30000,5.55000 '
      '52.30000,4.85000 51.90000,4.85000';

  /// Polygon around Greater London: includes London (51.51, -0.13), excludes Edinburgh.
  static const _londonPolygon =
      '51.28000,-0.52000 51.28000,0.34000 51.70000,0.34000 '
      '51.70000,-0.52000 51.28000,-0.52000';

  http.Response _meteoAlarmFeed({required bool uk}) {
    final warning = weather.knmiWarning;
    final updated = _wmsTime(_now);
    final feedPath = uk ? 'feeds-united-kingdom' : 'feeds-netherlands';
    final areaDesc = uk ? 'London &amp; South East England' : 'Utrecht';
    final countryId = uk ? 'UK' : 'NL';
    final idPrefix = uk ? '2.49.0.0.826.0.GB' : '2.49.0.0.528.0.NL';
    final entries = warning == null
        ? ''
        : () {
            final onset = _wmsTime(
              _start.add(Duration(minutes: warning.onsetMinutes)),
            );
            final expires = _wmsTime(
              _start.add(Duration(minutes: warning.expiresMinutes)),
            );
            final capUrl =
                'https://feeds.meteoalarm.org/api/v1/warnings/$feedPath/${warning.slug}';
            final count = uk ? 1 : 2;
            return [
              for (var i = 0; i < count; i++)
                '''
  <entry>
    <cap:areaDesc>$areaDesc</cap:areaDesc>
    <cap:event>${warning.eventEn}</cap:event>
    <cap:sent>$updated</cap:sent>
    <cap:onset>$onset</cap:onset>
    <cap:expires>$expires</cap:expires>
    <cap:severity>${warning.severity}</cap:severity>
    <cap:scope>Public</cap:scope>
    <cap:message_type>Alert</cap:message_type>
    <cap:status>Actual</cap:status>
    <cap:identifier>$idPrefix.${warning.slug}</cap:identifier>
    <link type="application/cap+xml" href="$capUrl"/>
    <id>$capUrl?index_info=$i</id>
    <title>${warning.headlineEn}</title>
    <updated>$updated</updated>
  </entry>''',
            ].join('\n');
          }();

    return http.Response(
      '''<?xml version="1.0" encoding="UTF-8"?>
<feed xmlns="http://www.w3.org/2005/Atom" xmlns:cap="urn:oasis:names:tc:emergency:cap:1.2">
  <id>tag:meteoalarm.org,2021-02-19:$countryId</id>
  <title>MeteoAlarm - Alerting Europe for Extreme Weather</title>
  <updated>$updated</updated>
$entries
</feed>''',
      200,
      headers: {'content-type': 'application/atom+xml; charset=utf-8'},
    );
  }

  http.Response _meteoAlarmCap(String path, {required bool uk}) {
    final warning = weather.knmiWarning;
    final prefix = uk
        ? '/api/v1/warnings/feeds-united-kingdom/'
        : '/api/v1/warnings/feeds-netherlands/';
    final slug = path.substring(prefix.length);
    if (warning == null || warning.slug != slug) {
      return http.Response('Not Found', 404);
    }
    final sent = _wmsTime(_start);
    final onset = _wmsTime(_start.add(Duration(minutes: warning.onsetMinutes)));
    final expires = _wmsTime(
      _start.add(Duration(minutes: warning.expiresMinutes)),
    );
    if (uk) {
      return http.Response(
        '''<?xml version="1.0" encoding="utf-8" standalone="yes" ?>
<alert xmlns="urn:oasis:names:tc:emergency:cap:1.2">
  <identifier>2.49.0.0.826.0.GB.${warning.slug}</identifier>
  <sender>https://www.metoffice.gov.uk/weather/warnings-and-advice/uk-warnings</sender>
  <sent>$sent</sent>
  <status>Actual</status>
  <msgType>Alert</msgType>
  <scope>Public</scope>
  <code>MCP:v2.0</code>
  <info>
    <language>en-GB</language>
    <category>Met</category>
    <event>${warning.eventEn}</event>
    <urgency>Expected</urgency>
    <severity>${warning.severity}</severity>
    <certainty>Observed</certainty>
    <onset>$onset</onset>
    <expires>$expires</expires>
    <senderName>UK Met Office</senderName>
    <headline>${warning.headlineEn}</headline>
    <description>${warning.descriptionEn}</description>
    <instruction>${warning.instructionEn}</instruction>
    <web>https://www.metoffice.gov.uk/weather/warnings-and-advice/uk-warnings</web>
    <parameter>
      <valueName>awareness_level</valueName>
      <value>${warning.awarenessLevel}</value>
    </parameter>
    <parameter>
      <valueName>awareness_type</valueName>
      <value>${warning.awarenessType}</value>
    </parameter>
    <area>
      <areaDesc>London &amp; South East England</areaDesc>
      <polygon>$_londonPolygon</polygon>
    </area>
  </info>
</alert>''',
        200,
        headers: {'content-type': 'text/xml; charset=utf-8'},
      );
    }
    return http.Response(
      '''<?xml version="1.0" encoding="utf-8" standalone="yes" ?>
<alert xmlns="urn:oasis:names:tc:emergency:cap:1.2">
  <identifier>2.49.0.0.528.0.NL.${warning.slug}</identifier>
  <sender>noreply@knmi.nl</sender>
  <sent>$sent</sent>
  <status>Actual</status>
  <msgType>Alert</msgType>
  <scope>Public</scope>
  <code>MCP:v2.0</code>
  <info>
    <language>en-GB</language>
    <category>Met</category>
    <event>${warning.eventEn}</event>
    <urgency>Expected</urgency>
    <severity>${warning.severity}</severity>
    <certainty>Observed</certainty>
    <onset>$onset</onset>
    <expires>$expires</expires>
    <senderName>KNMI Royal Netherlands Meteorological Institute</senderName>
    <headline>${warning.headlineEn}</headline>
    <description>${warning.descriptionEn}</description>
    <instruction>${warning.instructionEn}</instruction>
    <web>https://www.knmi.nl/nederland-nu/weer/waarschuwingen</web>
    <parameter>
      <valueName>awareness_level</valueName>
      <value>${warning.awarenessLevel}</value>
    </parameter>
    <parameter>
      <valueName>awareness_type</valueName>
      <value>${warning.awarenessType}</value>
    </parameter>
    <parameter>
      <valueName>use_polygon_over_geocode</valueName>
      <value>True</value>
    </parameter>
    <area>
      <areaDesc>Utrecht</areaDesc>
      <polygon>$_utrechtPolygon</polygon>
    </area>
  </info>
  <info>
    <language>nl-NL</language>
    <category>Met</category>
    <event>${warning.eventNl}</event>
    <urgency>Expected</urgency>
    <severity>${warning.severity}</severity>
    <certainty>Observed</certainty>
    <onset>$onset</onset>
    <expires>$expires</expires>
    <senderName>KNMI Royal Netherlands Meteorological Institute</senderName>
    <headline>${warning.headlineNl}</headline>
    <description>${warning.descriptionNl}</description>
    <instruction>${warning.instructionNl}</instruction>
    <web>https://www.knmi.nl/nederland-nu/weer/waarschuwingen</web>
    <parameter>
      <valueName>awareness_level</valueName>
      <value>${warning.awarenessLevel}</value>
    </parameter>
    <parameter>
      <valueName>awareness_type</valueName>
      <value>${warning.awarenessType}</value>
    </parameter>
    <parameter>
      <valueName>use_polygon_over_geocode</valueName>
      <value>True</value>
    </parameter>
    <area>
      <areaDesc>Utrecht</areaDesc>
      <polygon>$_utrechtPolygon</polygon>
    </area>
  </info>
</alert>''',
      200,
      headers: {'content-type': 'text/xml; charset=utf-8'},
    );
  }

  // EUMETNET OPERA static UK & Ireland radar (5-min observed + 2h forecast).

  static const _step10 = Duration(minutes: 10);

  static String _operaStamp(DateTime t) {
    String p2(int n) => n.toString().padLeft(2, '0');
    return '${t.year}${p2(t.month)}${p2(t.day)}T${p2(t.hour)}${p2(t.minute)}';
  }

  Future<http.Response> _operaFrames() async {
    if (weather.fault == CannedFault.radarSlow) {
      return Completer<http.Response>().future;
    }
    if (weather.fault == CannedFault.radarDown) {
      return http.Response('Service Unavailable', 503);
    }
    final latest = _newest;
    final latestStamp = _operaStamp(latest);
    final latestIso = _wmsTime(latest);
    final frames = <Map<String, Object>>[
      for (var i = 11; i >= 0; i--)
        () {
          final time = latest.subtract(_step5 * i);
          return {
            'time': _wmsTime(time),
            'file': '${_operaStamp(time)}Z.png',
            'kind': 'observed',
          };
        }(),
      for (var step = 1; step <= 12; step++)
        () {
          final lead = step * 10;
          final time = latest.add(_step10 * step);
          final leadStr = lead.toString().padLeft(3, '0');
          return {
            'time': _wmsTime(time),
            'file': '${latestStamp}Z+${leadStr}m.png',
            'kind': 'forecast',
            'baseTime': latestIso,
            'leadMinutes': lead,
          };
        }(),
    ];
    return _json({
      'region': 'uk',
      'source': 'EUMETNET OPERA',
      'license': 'CC BY 4.0',
      'bounds': {
        'west': -1224514,
        'south': 6274861,
        'east': 278299,
        'north': 8670316,
      },
      'width': 896,
      'height': 1428,
      'generated': _wmsTime(_now),
      'latestObserved': latestIso,
      'frames': frames,
    });
  }

  static final RegExp _operaPngPath = RegExp(
    r'^/radar/uk/(\d{4})(\d{2})(\d{2})T(\d{2})(\d{2})Z(?:\+(\d{3})m)?\.png$',
  );

  Future<http.Response> _operaPng(String path) async {
    if (weather.fault == CannedFault.radarSlow) {
      return Completer<http.Response>().future;
    }
    if (weather.fault == CannedFault.radarDown) {
      return http.Response('Service Unavailable', 503);
    }
    final match = _operaPngPath.firstMatch(path);
    if (match == null) {
      throw _BadRequest('Invalid OPERA radar PNG path: $path');
    }
    final baseTime = DateTime.utc(
      int.parse(match.group(1)!),
      int.parse(match.group(2)!),
      int.parse(match.group(3)!),
      int.parse(match.group(4)!),
      int.parse(match.group(5)!),
    );
    final lead = int.tryParse(match.group(6) ?? '') ?? 0;
    // Mirror the worker's 20-minute grace window: superseded forecast bases
    // older than 20 minutes are pruned and return 404.
    if (lead > 0 &&
        _newest.difference(baseTime) > const Duration(minutes: 20)) {
      return http.Response('Not Found', 404);
    }
    final frameTime = baseTime.add(Duration(minutes: lead));
    return http.Response.bytes(
      _operaUkPng(frameTime),
      200,
      headers: {
        'content-type': 'image/png',
        'cache-control': 'public, max-age=86400, immutable',
        'date': HttpDate.format(_now),
      },
    );
  }

  /// Small KNMI-paletted Web Mercator PNG covering UK & Ireland with the
  /// canned rain band shifted over London so tests and screenshots show rain.
  Uint8List _operaUkPng(DateTime time) {
    const width = 224;
    const height = 357;
    const west = -1224514.0;
    const south = 6274861.0;
    const east = 278299.0;
    const north = 8670316.0;
    const colors = [0x000000, 0xFFFFFF, 0xAAAAAA, 0x555555, 0xFF8080, 0xFF0000];
    final pixels = Uint8List(height * (width + 1));
    if (!_band.isEmpty) {
      // Shift Utrecht's rain band onto London (~584 km west, ~106 km south).
      const shiftX = 584000.0;
      const shiftY = 106000.0;
      final moved = _minutes(time) * _RainBand.metresPerMinute;
      for (var row = 0; row < height; row++) {
        final start = row * (width + 1);
        final y = north - (row + 0.5) * (north - south) / height + shiftY;
        final cellY = _RainBand.cellOf(y);
        for (var col = 0; col < width; col++) {
          final x = west + (col + 0.5) * (east - west) / width + shiftX - moved;
          pixels[start + 1 + col] = _band.levelAt(_RainBand.cellOf(x), cellY);
        }
      }
    }
    return Uint8List.fromList([
      ...const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A],
      ..._chunk('IHDR', [..._int32(width), ..._int32(height), 8, 3, 0, 0, 0]),
      ..._chunk('PLTE', [
        for (final c in colors) ...[c >> 16, c >> 8 & 0xFF, c & 0xFF],
      ]),
      ..._chunk('tRNS', [0, 255, 255, 255, 255, 255]),
      ..._chunk('IDAT', ZLibCodec(level: 1).encode(pixels)),
      ..._chunk('IEND', []),
    ]);
  }

  // KNMI's radar server.

  static const _step5 = Duration(minutes: 5);
  static const _nowcast = Duration(hours: 2);

  /// The measurement of the newest nowcast.
  DateTime get _newest {
    final step = _step5.inMilliseconds;
    final time = DateTime.fromMillisecondsSinceEpoch(
      _now.millisecondsSinceEpoch ~/ step * step,
      isUtc: true,
    );
    return weather.fault == CannedFault.radarOutdated
        ? time.subtract(const Duration(hours: 2))
        : time;
  }

  static const _history = Duration(days: 7);

  Future<http.Response> _knmi(http.Request request) async {
    final url = request.url;
    if (weather.fault == CannedFault.radarSlow) {
      return Completer<http.Response>().future;
    }
    if (weather.fault == CannedFault.radarDown) {
      return http.Response('Service Unavailable', 503);
    }
    if (weather.fault == CannedFault.radarQuota) {
      return http.Response('{"error":"Quota exceeded"}', 403);
    }
    if (url.host == 'api.dataplatform.knmi.nl' &&
        request.headers['Authorization'] != validKnmiKey) {
      return http.Response(
        '{"error": "Access to this API has been disallowed"}',
        403,
      );
    }
    // The app sends WMS parameters in both upper and lower case.
    final query = {
      for (final MapEntry(:key, :value) in url.queryParameters.entries)
        key.toLowerCase(): value,
    };
    void expect(String name, String value) {
      if (query[name]?.toLowerCase() != value.toLowerCase()) {
        throw _BadRequest('KNMI needs $name=$value, not ${query[name]}');
      }
    }

    expect('service', 'WMS');
    expect('dataset', 'radar_forecast_2.0');
    final what = query['request']?.toLowerCase();
    if (what == 'getcapabilities') return _capabilities();

    expect('version', '1.3.0');
    expect('layers', 'precipitation_nowcast');
    expect('crs', 'EPSG:3857');
    final times = [
      for (final t in (query['time'] ?? '').split(','))
        DateTime.tryParse(t) ??
            (throw _BadRequest('Not a time: "$t". KNMI answers ranges wrong')),
    ];
    if (times.any(_isUnknownTime)) return _unknownTime();
    final image = _Image(query);
    switch (what) {
      case 'getfeatureinfo':
        expect('query_layers', 'precipitation_nowcast');
        expect('info_format', 'application/json');
        // KNMI gives zeros or garbage here, which look like dry weather.
        for (final (i, t) in times.skip(1).indexed) {
          if (t.difference(times[i]) <= _step5) {
            throw _BadRequest('KNMI answers steps in a row wrong: skip one');
          }
        }
        final nowcast = DateTime.tryParse(query['dim_reference_time'] ?? '');
        if (nowcast == null ||
            nowcast.isAfter(_newest) ||
            _isUnknownTime(nowcast) ||
            times.any((t) => t.isAfter(nowcast.add(_nowcast)))) {
          return _unknownTime();
        }
        final (x, y) = image.at(int.parse(query['i']!), int.parse(query['j']!));
        return _json([
          {
            'name': 'precipitation_nowcast',
            'units': 'mm/hr',
            'dims': ['reference_time', 'time'],
            'data': {
              query['dim_reference_time']: {
                for (final time in times)
                  _wmsTime(time): _radarRate(x, y, time).toStringAsFixed(6),
              },
            },
          },
        ]);
      case 'getmap':
        expect('format', 'image/png');
        return http.Response.bytes(
          _png(image, times.single),
          200,
          headers: {'content-type': 'image/png'},
        );
    }
    throw _BadRequest('No canned answer for $url');
  }

  bool _isUnknownTime(DateTime t) =>
      t.millisecondsSinceEpoch % _step5.inMilliseconds != 0 ||
      t.isAfter(_newest.add(_nowcast)) ||
      t.isBefore(_newest.subtract(_history));

  static http.Response _unknownTime() => http.Response(
    '<?xml version="1.0"?><ServiceExceptionReport version="1.3.0">'
    '<ServiceException code="InvalidDimensionValue">Store has no results. '
    'Invalid dimension value for layer precipitation_nowcast;'
    '</ServiceException></ServiceExceptionReport>',
    404,
    headers: {'content-type': 'text/xml'},
  );

  http.Response _capabilities() {
    String dimension(String name, DateTime last) =>
        '<Dimension name="$name" units="ISO8601" default="${_wmsTime(last)}">'
        '${_wmsTime(_newest.subtract(_history))}/${_wmsTime(last)}/PT5M'
        '</Dimension>';
    return http.Response(
      '<WMS_Capabilities version="1.3.0"><Capability><Layer>'
      '<Layer queryable="1"><Name>precipitation_nowcast</Name>'
      '${dimension('time', _newest.add(_nowcast))}'
      '${dimension('reference_time', _newest)}'
      '</Layer></Layer></Capability></WMS_Capabilities>',
      200,
      headers: {'content-type': 'text/xml'},
    );
  }

  /// The image of when it rains hardest over Utrecht, [minutes] from now.
  Uint8List radarImage({int minutes = 50}) => _png(
    _Image({
      'bbox': '400000,6600000,700000,7000000',
      'width': '300',
      'height': '400',
    }),
    _now.add(Duration(minutes: minutes)),
  );

  static String _wmsTime(DateTime t) =>
      '${t.toIso8601String().substring(0, 19)}Z';

  Uint8List _png(_Image image, DateTime time) {
    final _Image(:width, :height) = image;
    // An image with a palette, like KNMI's, in KNMI's own colours: nothing and
    // from 0.1, 0.3, 1, 3 and 10 mm/h.
    const colors = [0x000000, 0xFFFFFF, 0xAAAAAA, 0x555555, 0xFF8080, 0xFF0000];
    final pixels = Uint8List(height * (width + 1));
    if (!_band.isEmpty) {
      final moved = _minutes(time) * _RainBand.metresPerMinute;
      final columns = [
        for (var column = 0; column < width; column++)
          _RainBand.cellOf(image.at(column, 0).$1 - moved),
      ];
      int? drawn;
      for (var row = 0; row < height; row++) {
        final start = row * (width + 1);
        final cell = _RainBand.cellOf(image.at(0, row).$2);
        if (cell == drawn) {
          // The same squares as the row above.
          pixels.setRange(start, start + width + 1, pixels, start - width - 1);
          continue;
        }
        drawn = cell;
        for (var column = 0; column < width; column++) {
          pixels[start + 1 + column] = _band.levelAt(columns[column], cell);
        }
      }
    }
    return Uint8List.fromList([
      ...const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A],
      ..._chunk('IHDR', [..._int32(width), ..._int32(height), 8, 3, 0, 0, 0]),
      ..._chunk('PLTE', [
        for (final c in colors) ...[c >> 16, c >> 8 & 0xFF, c & 0xFF],
      ]),
      ..._chunk('tRNS', [0, 255, 255, 255, 255, 255]),
      ..._chunk('IDAT', ZLibCodec(level: 1).encode(pixels)),
      ..._chunk('IEND', []),
    ]);
  }

  static List<int> _int32(int value) =>
      Uint8List(4)..buffer.asByteData().setUint32(0, value);

  static List<int> _chunk(String type, List<int> content) {
    final body = Uint8List.fromList([...type.codeUnits, ...content]);
    return [..._int32(content.length), ...body, ..._int32(pngChecksum(body))];
  }
}

class _BadRequest implements Exception {
  _BadRequest(this.message);
  final String message;

  @override
  String toString() => 'CannedServer: $message';
}

/// Where the weather was asked for.
class _Place {
  _Place(this.lat, this.lon, this.timezone);

  final double lat;
  final double lon;
  final String timezone;

  static const _radius = 6378137.0;
  double get x => lon * math.pi / 180 * _radius;
  double get y =>
      _radius * math.log(math.tan(math.pi / 4 + lat * math.pi / 360));

  bool get onRadar => KnmiRadarConstants.covers(lat, lon);
}

/// The part of the map that a WMS request is about.
class _Image {
  _Image(Map<String, String> query)
    : width = int.parse(query['width']!),
      height = int.parse(query['height']!),
      _edges = [
        for (final edge in query['bbox']!.split(',')) double.parse(edge),
      ];

  final int width;
  final int height;

  /// West, south, east and north.
  final List<double> _edges;

  /// The middle of a pixel, in Web Mercator metres.
  (double, double) at(int column, int row) => (
    _edges[0] + (column + 0.5) * (_edges[2] - _edges[0]) / width,
    _edges[3] - (row + 0.5) * (_edges[3] - _edges[1]) / height,
  );
}

/// Rain that starts and ends gently, with [peak] halfway.
double _wave(double at, num from, num to, double peak) => at <= from || at >= to
    ? 0
    : peak * math.sin(math.pi * (at - from) / (to - from));

/// The rain on the canned radar at the start, with the ragged edges and heavy
/// cores of a real rain band. Other moments show the same rain, moved to the
/// east.
class _RainBand {
  _RainBand(this._weather);

  final CannedWeather _weather;

  static const metresPerMinute = 1200.0;

  // Web Mercator metres.
  static const _utrechtX = 570000.0;
  static const _utrechtY = 6816000.0;

  /// The radar measures squares of 1 km.
  static const _cell = 1600.0;

  /// The images show the same rain, so each square is worked out once.
  final _levels = <int, int>{};

  bool get isEmpty => _weather.nearRain.isEmpty && !_weather.looseShowers;

  /// mm/h over Utrecht, [minutes] from the start.
  double overUtrecht(double minutes) =>
      _weather.nearRain.fold(0, (sum, shower) {
        final (from, to, peak) = shower;
        return sum + _wave(minutes, from, to, peak);
      });

  static int cellOf(double metres) => (metres / _cell).floor();

  /// Which of KNMI's intensities it is in a square. 0 is dry.
  int levelAt(int column, int row) {
    // The key is unique: there are fewer rows than that.
    return _levels[column * 100000 + row] ??= const [
      0.1,
      0.3,
      1.0,
      3.0,
      10.0,
    ].where((from) => rate(column * _cell, row * _cell) >= from).length;
  }

  /// mm/h at a point.
  double rate(double x, double y) {
    if (isEmpty) return 0;
    final north = y - _utrechtY;
    // On Utrecht's own latitude the rain is exactly what the series says.
    final free = 1 - math.exp(-math.pow(north / 14000, 2));
    // The band leans over, and its edges wander.
    final edge = 45 * (_noise(x / 70000, y / 70000) - 0.5) * free;
    final minutes = (_utrechtX - x - north * 0.35) / metresPerMinute + edge;
    var band = overUtrecht(minutes);
    if (band > 0) {
      final cores = math.pow(2 * _noise(x / 22000 + 40, y / 22000), 2.6);
      band *= 1 + (cores - 1) * free;
    }
    if (!_weather.looseShowers) return band;
    final shower = 9 * (_noise(x / 42000 + 90, y / 42000 + 7) - 0.66) * free;
    return math.max(band, shower);
  }

  /// Always the same random number from 0 to 1 for a point.
  static double _dot(int i, int j) {
    var n = (i * 374761393 + j * 668265263) & 0xFFFFFFFF;
    n = ((n ^ n >> 13) * 1274126177) & 0xFFFFFFFF;
    return ((n ^ n >> 16) & 0xFFFFFF) / 0x1000000;
  }

  /// Smooth noise from 0 to 1, in three octaves.
  static double _noise(double x, double y) =>
      (4 * _octave(x, y) + 2 * _octave(2 * x, 2 * y) + _octave(4 * x, 4 * y)) /
      7;

  static double _octave(double x, double y) {
    final column = x.floor();
    final row = y.floor();
    final (dx, dy) = (x - column, y - row);
    final right = dx * dx * (3 - 2 * dx);
    final up = dy * dy * (3 - 2 * dy);

    return (_dot(column, row) * (1 - right) + _dot(column + 1, row) * right) *
            (1 - up) +
        (_dot(column, row + 1) * (1 - right) +
                _dot(column + 1, row + 1) * right) *
            up;
  }
}

/// The real difference with UTC of the time zones in [cannedPlaces].
Duration utcOffsetOf(String timezone, DateTime utc) {
  /// The [nth] Sunday of [month], or the last one for 0, at [hour] UTC.
  DateTime sunday(int month, int nth, int hour) {
    if (nth == 0) {
      final last = DateTime.utc(utc.year, month + 1, 0, hour);
      return last.subtract(Duration(days: last.weekday % 7));
    }
    final first = DateTime.utc(utc.year, month, 1, hour);
    return first.add(Duration(days: (7 - first.weekday) % 7 + 7 * (nth - 1)));
  }

  bool between(DateTime from, DateTime to) =>
      !utc.isBefore(from) && utc.isBefore(to);
  final europe = between(sunday(3, 0, 1), sunday(10, 0, 1));
  // At 2:00 standard time, and back at 2:00 summer time.
  bool america(int standard) =>
      between(sunday(3, 2, 2 - standard), sunday(11, 1, 1 - standard));
  // 2:00 in Sydney is 16:00 UTC the day before.
  final sydney = !between(
    sunday(4, 1, 0).subtract(const Duration(hours: 8)),
    sunday(10, 1, 0).subtract(const Duration(hours: 8)),
  );
  final minutes = switch (timezone) {
    'Europe/Amsterdam' ||
    'Europe/Berlin' ||
    'Europe/Brussels' ||
    'Europe/Oslo' ||
    'Europe/Paris' => europe ? 120 : 60,
    'Europe/London' => europe ? 60 : 0,
    'Atlantic/Reykjavik' => 0,
    'America/New_York' || 'America/Toronto' => america(-5) ? -240 : -300,
    'America/Chicago' => america(-6) ? -300 : -360,
    'America/Paramaribo' => -180,
    'Africa/Johannesburg' => 120,
    'Asia/Kathmandu' => 345,
    'Asia/Tokyo' => 540,
    'Australia/Sydney' => sydney ? 660 : 600,
    _ => throw ArgumentError('Add $timezone to utcOffsetOf'),
  };
  return Duration(minutes: minutes);
}
