import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_weather/domain/models/radar_frame.dart';
import 'package:flutter_weather/domain/models/weather_models.dart';
import 'package:flutter_weather/services/knmi_gfi.dart';
import 'package:flutter_weather/services/knmi_service.dart';
import 'package:flutter_weather/utils/cache_store.dart';
import 'package:flutter_weather/utils/knmi_api_client.dart';
import 'package:flutter_weather/utils/result.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  _knmiFeedTests();
  _savedSeriesTests();

  test('Open-Meteo minutely_15 sums become mm/h', () {
    // Open-Meteo's minutely_15 precipitation is the mm that fell in the
    // preceding 15 minutes: 0.625 mm in 15 min is 2.5 mm/h (Moderate).
    final forecast = MinutelyForecast.fromJson({
      'time': ['2026-04-20T12:00', '2026-04-20T12:15', '2026-04-20T12:30'],
      'precipitation': [0, 0.1, 0.625],
    });
    expect(forecast.precipitation, [0.0, 0.4, 2.5]);
    // Open-Meteo stamps the end of each 15 minutes; the model keeps the start,
    // or rain would seem to begin 15 minutes late.
    expect(forecast.times.last, DateTime.utc(2026, 4, 20, 12, 15));
    expect(forecast.step, const Duration(minutes: 15));
  });

  test('KNMI nowcast values stay mm/h', () {
    // KNMI's WMS already serves precipitation_nowcast in mm/h.
    MinutelyForecast? parse(List<String> values) => KnmiGfi.parseSeries([
      {
        'data': {
          '2026-04-20T12:00:00Z': {
            for (final (i, value) in values.indexed)
              '2026-04-20T12:${i}5:00Z': value,
          },
        },
      },
    ]);
    expect(parse(['2.500000', '-0.000000'])!.precipitation, [2.5, 0]);
    // KNMI's server can send memory garbage: rather no radar than that.
    expect(parse(['0.1', '8.9e230']), isNull);
    expect(parse(['0.1', '-3']), isNull);
    expect(parse(['0.1', 'nodata']), isNull);
    expect(parse([]), isNull);
  });

  // KNMI gives false zeros for steps in a row, so the app asks for every other
  // step, twice.
  Future<(List<Uri>, MinutelyForecast?)> fetchSeries({
    bool Function(Uri)? fails,
  }) async {
    final asked = <Uri>[];
    final service = KNMIService(
      cacheStore: _NoCache(),
      clock: () => DateTime.utc(2026, 12, 23, 10, 8),
      apiClient: KnmiApiClient(
        httpClient: MockClient((request) async {
          final query = request.url.queryParameters;
          asked.add(request.url);
          if (fails?.call(request.url) ?? false) return http.Response('', 500);
          return http.Response(
            json.encode([
              {
                'data': {
                  query['DIM_reference_time']: {
                    for (final t in query['TIME']!.split(','))
                      t: '${DateTime.parse(t).minute}',
                  },
                },
              },
            ]),
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
      ),
    );
    final result = await service.fetchPrecipitationSeries(
      lat: 53.22,
      lon: 6.57,
      frames: KNMIService.nextHour(DateTime.utc(2026, 12, 23, 10, 8)),
    );
    return (asked, (result as Ok<MinutelyForecast?>).value);
  }

  test('asks KNMI for no two steps in a row', () async {
    final (asked, series) = await fetchSeries();
    expect(asked, hasLength(2));
    for (final uri in asked) {
      final query = uri.queryParameters;
      final times = query['TIME']!.split(',').map(DateTime.parse).toList();
      for (var i = 1; i < times.length; i++) {
        expect(times[i].difference(times[i - 1]).inMinutes, 10);
      }
      expect(query['DIM_reference_time'], '2026-12-23T10:00:00Z');
      // Groningen on the map's image of 1000 x 1072 pixels.
      expect((query['I'], query['J']), ('605', '437'));
    }
    expect(series!.times.first, DateTime.utc(2026, 12, 23, 10));
    expect(series.step, const Duration(minutes: 5));
    expect(series.precipitation.take(4), [0, 5, 10, 15]);
    expect(series.times, hasLength(14));
  });

  test('half of the KNMI answers still makes a series', () async {
    final (_, series) = await fetchSeries(
      fails: (uri) => uri.queryParameters['TIME']!.contains('T10:05'),
    );
    expect(series!.step, const Duration(minutes: 10));
    expect(series.precipitation.take(3), [0, 10, 20]);
  });
}

void _savedSeriesTests() {
  test('the last series stays in use when KNMI fails', () async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    final now = DateTime.now().toUtc();
    Future<MinutelyForecast?> last() => KNMIService().lastPrecipitationSeries(
      lat: 52,
      lon: 5,
    );
    expect(await last(), isNull);
    await CacheStore().write('knmi_precip_52.0000_5.0000', [
      {
        'data': {
          'nowcast': {now.toIso8601String(): '1.5'},
        },
      },
    ], now.subtract(const Duration(minutes: 1)));
    expect((await last())?.precipitation, [1.5]);

    final offline = KNMIService(
      apiClient: KnmiApiClient(
        httpClient: MockClient((_) async => http.Response('', 500)),
      ),
    );
    final result = await offline.fetchPrecipitationSeries(
      lat: 52,
      lon: 5,
      frames: [
        for (var i = 0; i < 25; i++)
          RadarFrame(
            frameId: '$i',
            time: now.add(Duration(minutes: 5 * i)),
            issuedAt: now,
          ),
      ],
    );
    expect((result as Ok<MinutelyForecast?>).value?.precipitation, [1.5]);
  });
}

const _stalledCapabilities = '''
<WMS_Capabilities><Capability><Layer><Layer>
<Name>precipitation_nowcast</Name>
<Dimension name="time">2026-12-23T08:00:00Z/2026-12-23T12:00:00Z/PT5M</Dimension>
</Layer></Layer></Capability></WMS_Capabilities>''';

/// The newest nowcast is of 10:00 and runs until 12:00.
void _knmiFeedTests() {
  late int seriesRequests;
  late bool failsHalf;
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    seriesRequests = 0;
    failsHalf = false;
  });

  KNMIService knmiAt(int hour, int minute) => KNMIService(
    clock: () => DateTime.utc(2026, 12, 23, hour, minute),
    apiClient: KnmiApiClient(
      httpClient: MockClient((request) async {
        final query = request.url.queryParameters;
        if (query['REQUEST'] == 'GetCapabilities') {
          return http.Response(_stalledCapabilities, 200);
        }
        seriesRequests++;
        final times = query['TIME']!.split(',');
        if (failsHalf && times.first.contains(':05:')) {
          return http.Response('', 500);
        }
        return http.Response(
          json.encode([
            {
              'data': {
                query['DIM_reference_time']: {for (final t in times) t: '1'},
              },
            },
          ]),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    ),
  );

  Future<List<RadarFrame>> frames(KNMIService knmi) async =>
      (await knmi.fetchRadarFrames() as Ok<List<RadarFrame>>).value;

  Future<MinutelyForecast?> series(
    KNMIService knmi, {
    bool forceRefresh = false,
  }) async =>
      (await knmi.fetchPrecipitationSeries(
                lat: 52,
                lon: 5,
                frames: KNMIService.nextHour(DateTime.utc(2026, 12, 23, 10, 6)),
                forceRefresh: forceRefresh,
              )
              as Ok<MinutelyForecast?>)
          .value;

  test('when KNMI stops making nowcasts, the last one gets too old', () async {
    final fresh = await frames(knmiAt(10, 10));
    expect(fresh.last.issuedAt, DateTime.utc(2026, 12, 23, 10));
    expect(await frames(knmiAt(10, 45)), isEmpty);

    // Downloaded just now, but measured long ago.
    expect(
      (await series(knmiAt(10, 10)))!.issuedAt,
      DateTime.utc(2026, 12, 23, 10),
    );
    expect(await series(knmiAt(10, 45)), isNull);
  });

  test('a refresh asks KNMI for a new series', () async {
    final knmi = knmiAt(10, 10);
    await series(knmi);
    await series(knmi);
    expect(seriesRequests, 2, reason: 'one per half, then from the cache');
    await series(knmi, forceRefresh: true);
    expect(seriesRequests, 4);
  });

  test('half a series is shown, but not kept', () async {
    final knmi = knmiAt(10, 10);
    failsHalf = true;
    expect((await series(knmi))!.step, const Duration(minutes: 10));
    failsHalf = false;
    expect((await series(knmi))!.step, const Duration(minutes: 5));
  });
}

class _NoCache extends CacheStore {
  @override
  Future<CachedValue> getOrFetchDated({
    required String key,
    required DateTime expiresAt,
    required Future<dynamic> Function() fetch,
    bool forceRefresh = false,
  }) async => CachedValue(await fetch(), savedAt: DateTime.now());
}
