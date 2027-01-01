import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_weather/data/services/open_meteo_api_client.dart';
import 'package:flutter_weather/domain/models/precipitation_nowcast.dart';
import 'package:flutter_weather/domain/models/rain_outlook.dart';
import 'package:flutter_weather/domain/models/weather_models.dart';
import 'package:flutter_weather/services/composite_radar_provider.dart';
import 'package:flutter_weather/services/knmi_service.dart';
import 'package:flutter_weather/services/knmi_warnings_service.dart';
import 'package:flutter_weather/services/open_meteo_service.dart';
import 'package:flutter_weather/services/opera_radar_service.dart';
import 'package:flutter_weather/services/precipitation_nowcast_service.dart';
import 'package:flutter_weather/utils/knmi_api_client.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'support/canned_places.dart';
import 'support/canned_weather.dart';

/// Checks the dataset itself: what the app makes of each [CannedWeather], that
/// its sources agree, and that wrong requests fail.
void main() {
  setUp(
    () => SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty(),
  );

  /// What the app's own services make of [weather].
  Future<PrecipitationNowcast> load(
    CannedWeather weather, {
    double lat = 52.0907,
    double lon = 5.1214,
  }) {
    final server = CannedServer(weather);
    final radar = CompositeRadarProvider(
      primary: KNMIService(
        apiClient: KnmiApiClient(httpClient: server.client()),
      ),
      fallback: OperaRadarService(httpClient: server.client()),
    );
    addTearDown(radar.close);
    final warnings = KnmiWarningsService(httpClient: server.client());
    addTearDown(warnings.close);
    return PrecipitationNowcastService(
      radarProvider: radar,
      weatherProvider: OpenMeteoService(httpClient: server.client()),
      warningsProvider: warnings,
    ).getNowcast(lat: lat, lon: lon).last;
  }

  group('the app sees', () {
    const expected =
        <CannedWeather, (RainOutlookKind, WeatherAlertKind?, bool)>{
          // What the headline says, the warning, and whether KNMI's series is
          // on the chart.
          CannedWeather.rain: (RainOutlookKind.rainLater, null, true),
          CannedWeather.dry: (RainOutlookKind.dry, null, true),
          CannedWeather.steadyRain: (RainOutlookKind.rainNow, null, true),
          CannedWeather.drizzle: (RainOutlookKind.rainNow, null, true),
          CannedWeather.drops: (RainOutlookKind.drops, null, true),
          CannedWeather.dropsThenRain: (
            RainOutlookKind.rainLater,
            null,
            true,
          ),
          CannedWeather.showers: (RainOutlookKind.rainNow, null, true),
          CannedWeather.downpour: (
            RainOutlookKind.rainLater,
            WeatherAlertKind.heavyRain,
            true,
          ),
          CannedWeather.thunderstorm: (
            RainOutlookKind.rainLater,
            WeatherAlertKind.thunderstorm,
            true,
          ),
          CannedWeather.snow: (RainOutlookKind.rainNow, null, true),
          CannedWeather.freezingRain: (
            RainOutlookKind.rainLater,
            WeatherAlertKind.ice,
            true,
          ),
          CannedWeather.heat: (
            RainOutlookKind.dry,
            WeatherAlertKind.heat,
            true,
          ),
          CannedWeather.storm: (RainOutlookKind.rainLater, null, true),
          CannedWeather.fog: (RainOutlookKind.dry, null, true),
          CannedWeather.radarOnly: (RainOutlookKind.rainLater, null, true),
          CannedWeather.radarQuota: (RainOutlookKind.rainLater, null, false),
          CannedWeather.radarDown: (RainOutlookKind.rainLater, null, false),
          CannedWeather.radarOutdated: (RainOutlookKind.rainLater, null, false),
          CannedWeather.gaps: (RainOutlookKind.rainLater, null, true),
        };

    for (final weather in CannedWeather.values) {
      if (weather == CannedWeather.offline) {
        test('an error in offline', () => expect(load(weather), throwsA(anything)));
        continue;
      }
      // Takes as long as the app waits; passing_time_test.dart has it.
      if (weather == CannedWeather.radarSlow) continue;
      test('the right outlook in ${weather.name}', () async {
        final nowcast = await load(weather);
        final data = nowcast.weather;
        final outlook = RainOutlook.from(
          data.minutely,
          DateTime.now().toUtc(),
        );
        expect((
          outlook.kind,
          data.alert?.kind,
          data.minutely.isRadar,
        ), expected[weather]);
        expect(data.airQuality == null, weather == CannedWeather.gaps);
        if (weather.modelSeesRain && weather.nearRain.isNotEmpty) {
          // In mm/h, also from Open-Meteo, which gives mm per 15 minutes.
          final peak = weather.nearRain.map((r) => r.$3).reduce(math.max);
          expect(
            data.minutely.precipitation.reduce(math.max),
            inInclusiveRange(peak * 0.6, peak * 1.1),
          );
        }
      });
    }
  });

  test('every air quality level is there', () {
    expect({
      for (final weather in CannedWeather.values)
        AirQuality(aqi: weather.airQuality.$1, pm2_5: 0, ozone: 0).level,
    }, AirQualityLevel.values.toSet());
  });

  test('every KNMI warning level is there and matches Utrecht only', () async {
    final levels = <KnmiWarningLevel>{};
    for (final weather in CannedWeather.values) {
      if (weather.knmiWarning == null) continue;
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      final utrecht = await load(weather);
      expect(utrecht.weather.warnings, hasLength(1), reason: weather.name);
      levels.add(utrecht.weather.warnings.single.level);

      // Groningen is outside Utrecht's warning polygon.
      final groningen = await load(weather, lat: 53.2194, lon: 6.5665);
      expect(groningen.weather.warnings, isEmpty, reason: weather.name);
    }
    expect(levels, KnmiWarningLevel.values.toSet());
  });

  test('London gets OPERA observed + forecast radar frames and UK Met Office warnings', () async {
    final londonRain = await load(
      CannedWeather.rain,
      lat: 51.50853,
      lon: -0.12574,
    );
    expect(londonRain.frames.length, greaterThanOrEqualTo(12));
    expect(londonRain.frames.any((f) => f.isMeasured), isTrue);
    expect(londonRain.frames.any((f) => !f.isMeasured), isTrue);
    expect(londonRain.weather.minutely.isRadar, isFalse);
    expect(londonRain.weather.timezone, 'Europe/London');

    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    final londonStorm = await load(
      CannedWeather.thunderstorm,
      lat: 51.50853,
      lon: -0.12574,
    );
    expect(londonStorm.weather.warnings, hasLength(1));
    expect(londonStorm.weather.warnings.single.displayIssuer, 'Met Office');
    expect(londonStorm.weather.warnings.single.level, KnmiWarningLevel.orange);
  });

  test('a place gets the rain that the map shows there', () async {
    // The rain comes from the west: a place in the east has it later.
    DateTime start(PrecipitationNowcast n) =>
        RainOutlook.from(n.weather.minutely, DateTime.now().toUtc()).start!;
    final utrecht = await load(CannedWeather.radarOnly);
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    final east = await load(CannedWeather.radarOnly, lat: 52.09, lon: 5.6);
    expect(
      start(east).difference(start(utrecht)).inMinutes,
      inInclusiveRange(35, 55),
    );
  });

  // The app must be fine at any moment, so the data must be too: the middle of
  // the day, around midnight, and the day the clocks change.
  final moments = [
    DateTime.utc(2026, 12, 24, 11, 7),
    DateTime.utc(2026, 7, 1, 21, 58),
    DateTime.utc(2026, 6, 30, 22),
    DateTime.utc(2026, 3, 29, 0, 59, 59),
    DateTime.utc(2028, 2, 29, 23, 44),
  ];

  Future<Map<String, dynamic>> forecast(
    CannedServer server,
    Map<String, String> query, {
    double lat = 52.09,
    double lon = 5.12,
  }) async {
    final response = await server.client().get(
      Uri.https('api.open-meteo.com', '/v1/forecast', {
        'latitude': '$lat',
        'longitude': '$lon',
        'timezone': 'auto',
        ...query,
      }),
    );
    expect(response.statusCode, 200, reason: response.body);
    return json.decode(response.body) as Map<String, dynamic>;
  }

  test('quarters, hours and days add up at any time of the year', () async {
    double sum(Iterable<dynamic> values) =>
        values.fold(0.0, (a, b) => a + (b as num));
    for (final moment in moments) {
      for (final weather in [
        for (final w in CannedWeather.values)
          if (w.fault == CannedFault.none) w,
      ]) {
        for (final place in [cannedPlaces.first, cannedPlaces.last]) {
          final reason = '${weather.name} in ${place.timezone} at $moment';
          final answer = await forecast(
            CannedServer(weather, now: () => moment),
            const {
              'hourly': 'temperature_2m,precipitation,weather_code',
              'daily':
                  'temperature_2m_max,temperature_2m_min,precipitation_sum,'
                  'weather_code',
              'minutely_15': 'precipitation',
              'forecast_minutely_15': '192',
              'forecast_days': '4',
            },
            lat: place.lat,
            lon: place.lon,
          );
          final {
            'hourly': Map<String, dynamic> hourly,
            'daily': Map<String, dynamic> daily,
            'minutely_15': Map<String, dynamic> quarters,
          } = answer;
          final hours = (hourly['time'] as List).cast<String>();
          for (final (i, day) in (daily['time'] as List).take(3).indexed) {
            expect(hours[i * 24], '${day}T00:00', reason: reason);
            List<dynamic> of(String name, int first) =>
                (hourly[name] as List).sublist(
                  i * 24 + first,
                  i * 24 + first + 24,
                );
            expect(
              daily['precipitation_sum'][i],
              closeTo(sum(of('precipitation', 1)), 0.01),
              reason: reason,
            );
            expect(
              of('temperature_2m', 0),
              everyElement(
                inInclusiveRange(
                  daily['temperature_2m_min'][i] as num,
                  daily['temperature_2m_max'][i] as num,
                ),
              ),
              reason: reason,
            );
            expect(
              of('weather_code', 1),
              contains(daily['weather_code'][i]),
              reason: reason,
            );
          }
          // The first full hour of quarters ends at an o'clock.
          final times = (quarters['time'] as List).cast<String>();
          final end = times.indexWhere((t) => t.endsWith(':00'), 3);
          expect(
            sum((quarters['precipitation'] as List).sublist(end - 3, end + 1)),
            closeTo(hourly['precipitation'][hours.indexOf(times[end])] as num, 0.03),
            reason: reason,
          );
        }
      }
    }
  });

  test('has the real time zones and daylight', () async {
    Future<(double, String)> at(DateTime moment, String name) async {
      final place = cannedPlaces.firstWhere((p) => p.names['en']!.$1 == name);
      final answer = await forecast(
        CannedServer(CannedWeather.dry, now: () => moment),
        const {'hourly': 'is_day', 'forecast_days': '1'},
        lat: place.lat,
        lon: place.lon,
      );
      final day = answer['hourly']['is_day'] as List;
      return (
        (answer['utc_offset_seconds'] as int) / 3600,
        '${day.indexOf(1)}-${day.lastIndexOf(1)}',
      );
    }

    // The daylight that Open-Meteo gave on that day.
    expect(await at(DateTime.utc(2026, 12, 24, 13), 'Utrecht'), (1.0, '9-16'));
    expect((await at(DateTime.utc(2026, 7, 2), 'Utrecht')).$1, 2);
    expect((await at(DateTime.utc(2026, 3, 29, 0, 59), 'Utrecht')).$1, 1);
    expect((await at(DateTime.utc(2026, 3, 29, 1), 'Utrecht')).$1, 2);
    expect((await at(DateTime.utc(2026, 10, 25, 1), 'Utrecht')).$1, 1);
    expect((await at(DateTime.utc(2026, 7, 2), 'Kathmandu')).$1, 5.75);
    expect((await at(DateTime.utc(2026, 3, 8, 6, 59), 'New York')).$1, -5);
    expect((await at(DateTime.utc(2026, 3, 8, 7), 'New York')).$1, -4);
    expect((await at(DateTime.utc(2026, 11, 1, 6), 'New York')).$1, -5);
    expect((await at(DateTime.utc(2026, 10, 3, 16), 'Sydney')).$1, 11);
    expect((await at(DateTime.utc(2026, 4, 4, 16), 'Sydney')).$1, 10);
  });

  test('finds places as the real search does', () async {
    final client = OpenMeteoApiClient(
      httpClient: CannedServer(CannedWeather.dry).client(),
    );
    Future<List<String>?> search(String query, [String language = 'nl']) async {
      final answer = await client.searchPlaces(query: query, language: language);
      return (answer['results'] as List?)
          ?.map((r) => '${r['name']}, ${r['country_code']}')
          .toList();
    }

    expect(await search('bergen'), ['Bergen, NO', 'Bergen, NL', 'Bergen, US']);
    expect(await search('Gron'), ['Groningen, NL']);
    expect(await search('Köln', 'de'), ['Köln, DE']);
    expect(await search('Den Haag'), ['Den Haag, NL']);
    expect(await search('Gr'), isNull);
    expect(await search('Xyzzy'), isNull);
  });

  group('refuses', () {
    final now = DateTime.utc(2026, 12, 24, 12);
    Future<http.Response> get(String url, {Map<String, String>? headers}) =>
        CannedServer(
          CannedWeather.rain,
          now: () => now,
        ).client().get(Uri.parse(url), headers: headers);
    const openMeteo =
        'https://api.open-meteo.com/v1/forecast'
        '?latitude=52.09&longitude=5.12&timezone=auto';
    const knmi = 'dataplatform.knmi.nl/wms/adaguc-server'
        '?DATASET=radar_forecast_2.0&SERVICE=WMS';
    const info =
        'https://anonymous.api.$knmi&VERSION=1.3.0'
        '&LAYERS=precipitation_nowcast&CRS=EPSG:3857&WIDTH=1000&HEIGHT=1072'
        '&BBOX=0,6257114,1208530,7553154&REQUEST=GetFeatureInfo'
        '&QUERY_LAYERS=precipitation_nowcast&INFO_FORMAT=application/json'
        '&I=471&J=609&DIM_reference_time=2026-12-24T12:00:00Z';

    test('an unknown variable, parameter or service', () async {
      for (final url in [
        '$openMeteo&current=nonsense',
        '$openMeteo&hourly=nonsense',
        '$openMeteo&daily=nonsense',
        '$openMeteo&hourly=is_day&models=icon',
        '$openMeteo&hourly=is_day&forecast_days=17',
        'https://example.com/',
      ]) {
        expect((await get(url)).statusCode, 400, reason: url);
      }
    });

    test('times that KNMI answers wrong or does not have', () async {
      Future<int> status(String time) async =>
          (await get('$info&TIME=$time')).statusCode;
      expect(await status('2026-12-24T12:00:00Z,2026-12-24T12:10:00Z'), 200);
      expect(await status('2026-12-24T12:00:00Z,2026-12-24T12:05:00Z'), 400);
      expect(await status('2026-12-24T12:00:00Z/2026-12-24T13:00:00Z'), 400);
      expect(await status('2026-12-24T14:05:00Z'), 404);
      expect(await status('2026-12-24T12:01:00Z'), 404);
    });

    test('a wrong KNMI key', () async {
      Future<int> status(String key) async => (await get(
        'https://api.$knmi&REQUEST=GetCapabilities',
        headers: {'Authorization': key},
      )).statusCode;
      expect(await status('wrong'), 403);
      expect(await status(CannedServer.validKnmiKey), 200);
    });
  });

  test('tests cannot reach the network', () {
    final url = Uri.parse('https://api.open-meteo.com/v1/forecast');
    expect(http.get(url), throwsUnsupportedError);
    expect(() => HttpClient().getUrl(url), throwsUnsupportedError);
  });
}
