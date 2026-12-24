import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_weather/services/knmi_warnings_service.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

String _capXml({
  required String id,
  required String level,
  required String type,
  required String headline,
  required String onset,
  required String expires,
  required String polygon,
}) => '''<?xml version="1.0" encoding="utf-8"?>
<alert xmlns="urn:oasis:names:tc:emergency:cap:1.2">
  <identifier>$id</identifier>
  <status>Actual</status>
  <msgType>Alert</msgType>
  <scope>Public</scope>
  <info>
    <language>en-GB</language>
    <onset>$onset</onset>
    <expires>$expires</expires>
    <headline>$headline</headline>
    <description>Details for $headline</description>
    <parameter>
      <valueName>awareness_level</valueName>
      <value>$level</value>
    </parameter>
    <parameter>
      <valueName>awareness_type</valueName>
      <value>$type</value>
    </parameter>
    <area>
      <areaDesc>Utrecht</areaDesc>
      <polygon>$polygon</polygon>
    </area>
  </info>
</alert>''';

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  test('skips network outside the Netherlands and on web', () async {
    var calls = 0;
    final client = MockClient((_) async {
      calls++;
      return http.Response('', 500);
    });

    final service = KnmiWarningsService(httpClient: client, isWeb: false);
    // London
    expect(await service.fetchWarnings(lat: 51.5074, lon: -0.1278), isEmpty);
    // New York
    expect(await service.fetchWarnings(lat: 40.7128, lon: -74.0060), isEmpty);
    expect(calls, 0);

    final webService = KnmiWarningsService(httpClient: client, isWeb: true);
    expect(await webService.fetchWarnings(lat: 52.09, lon: 5.12), isEmpty);
    expect(calls, 0);
  });

  test('caches NL snapshot across cities and sorts by severity then active', () async {
    final now = DateTime.utc(2026, 12, 24, 12);
    var feedCalls = 0;
    var capCalls = 0;
    const nlPoly = '51.9,4.8 51.9,5.5 52.3,5.5 52.3,4.8 51.9,4.8';

    final client = MockClient((request) async {
      if (request.url == KnmiWarningsService.feedUri) {
        feedCalls++;
        return http.Response('''<?xml version="1.0" encoding="UTF-8"?>
<feed xmlns="http://www.w3.org/2005/Atom" xmlns:cap="urn:oasis:names:tc:emergency:cap:1.2">
  <entry>
    <cap:status>Actual</cap:status>
    <cap:severity>Moderate</cap:severity>
    <link type="application/cap+xml" href="https://feeds.meteoalarm.org/api/v1/warnings/feeds-netherlands/w-yellow-later"/>
  </entry>
  <entry>
    <cap:status>Actual</cap:status>
    <cap:severity>Extreme</cap:severity>
    <link type="application/cap+xml" href="https://feeds.meteoalarm.org/api/v1/warnings/feeds-netherlands/w-red-active"/>
  </entry>
  <entry>
    <cap:status>Actual</cap:status>
    <cap:severity>Moderate</cap:severity>
    <link type="application/cap+xml" href="https://feeds.meteoalarm.org/api/v1/warnings/feeds-netherlands/w-yellow-active"/>
  </entry>
</feed>''', 200);
      }
      capCalls++;
      return switch (request.url.pathSegments.last) {
        'w-yellow-later' => http.Response(
          _capXml(
            id: 'yellow-later',
            level: '2; yellow; Moderate',
            type: '4; Fog',
            headline: 'Fog tonight',
            onset: '2026-12-24T15:00:00Z',
            expires: '2026-12-24T22:00:00Z',
            polygon: nlPoly,
          ),
          200,
        ),
        'w-red-active' => http.Response(
          _capXml(
            id: 'red-active',
            level: '4; red; Extreme',
            type: '1; Wind',
            headline: 'Severe storm',
            onset: '2026-12-24T11:00:00Z',
            expires: '2026-12-24T18:00:00Z',
            polygon: nlPoly,
          ),
          200,
        ),
        'w-yellow-active' => http.Response(
          _capXml(
            id: 'yellow-active',
            level: '2; yellow; Moderate',
            type: '10; Rain',
            headline: 'Heavy rain now',
            onset: '2026-12-24T11:30:00Z',
            expires: '2026-12-24T16:00:00Z',
            polygon: nlPoly,
          ),
          200,
        ),
        _ => http.Response('Not found', 404),
      };
    });

    await withClock(Clock.fixed(now), () async {
      final service = KnmiWarningsService(httpClient: client, isWeb: false);
      final utrecht = await service.fetchWarnings(lat: 52.09, lon: 5.12);
      expect(utrecht.map((w) => w.id).toList(), [
        'red-active',
        'yellow-active',
        'yellow-later',
      ]);
      expect(feedCalls, 1);
      expect(capCalls, 3);

      // Switching to Groningen uses cached snapshot (0 extra network calls).
      final groningen = await service.fetchWarnings(lat: 53.22, lon: 6.57);
      expect(groningen, isEmpty);
      expect(feedCalls, 1);

      // Cached read returns Utrecht warnings without touching network.
      final cached = await service.lastWarnings(lat: 52.09, lon: 5.12);
      expect(cached.length, 3);
      expect(feedCalls, 1);

      // forceRefresh bypasses cache.
      await service.fetchWarnings(lat: 52.09, lon: 5.12, forceRefresh: true);
      expect(feedCalls, 2);
    });
  });

  test('drops cached snapshot older than 2 hours when offline', () async {
    final t0 = DateTime.utc(2026, 12, 24, 12);
    var fail = false;
    final client = MockClient((request) async {
      if (fail) return http.Response('Down', 503);
      if (request.url == KnmiWarningsService.feedUri) {
        return http.Response('''<?xml version="1.0" encoding="UTF-8"?>
<feed xmlns="http://www.w3.org/2005/Atom" xmlns:cap="urn:oasis:names:tc:emergency:cap:1.2">
  <entry>
    <link type="application/cap+xml" href="https://feeds.meteoalarm.org/api/v1/warnings/feeds-netherlands/w1"/>
  </entry>
</feed>''', 200);
      }
      return http.Response(
        _capXml(
          id: 'w1',
          level: '3; orange; Severe',
          type: '1; Wind',
          headline: 'Storm',
          onset: '2026-12-24T11:00:00Z',
          expires: '2026-12-25T18:00:00Z',
          polygon: '51.9,4.8 51.9,5.5 52.3,5.5 52.3,4.8 51.9,4.8',
        ),
        200,
      );
    });

    final service = KnmiWarningsService(httpClient: client, isWeb: false);
    await withClock(Clock.fixed(t0), () async {
      expect(await service.fetchWarnings(lat: 52.09, lon: 5.12), hasLength(1));
    });

    fail = true;
    // 3 hours later while offline: snapshot is too old to trust.
    await withClock(Clock.fixed(t0.add(const Duration(hours: 3))), () async {
      expect(await service.fetchWarnings(lat: 52.09, lon: 5.12), isEmpty);
    });
  });

  test('keeps cached warning when a CAP alert download returns 503', () async {
    final t0 = DateTime.utc(2026, 12, 24, 12);
    var failCap = false;
    final client = MockClient((request) async {
      if (request.url == KnmiWarningsService.feedUri) {
        return http.Response('''<?xml version="1.0" encoding="UTF-8"?>
<feed xmlns="http://www.w3.org/2005/Atom" xmlns:cap="urn:oasis:names:tc:emergency:cap:1.2">
  <entry>
    <cap:severity>Extreme</cap:severity>
    <link type="application/cap+xml" href="https://feeds.meteoalarm.org/api/v1/warnings/feeds-netherlands/w1"/>
  </entry>
</feed>''', 200);
      }
      if (failCap) return http.Response('Service Unavailable', 503);
      return http.Response(
        _capXml(
          id: 'w1',
          level: '4; red; Extreme',
          type: '1; Wind',
          headline: 'Severe storm',
          onset: '2026-12-24T11:00:00Z',
          expires: '2026-12-24T20:00:00Z',
          polygon: '51.9,4.8 51.9,5.5 52.3,5.5 52.3,4.8 51.9,4.8',
        ),
        200,
      );
    });

    final service = KnmiWarningsService(httpClient: client, isWeb: false);
    await withClock(Clock.fixed(t0), () async {
      expect(await service.fetchWarnings(lat: 52.09, lon: 5.12), hasLength(1));
    });

    // CAP URL returns 503 on refresh: previous valid warning must stay instead
    // of being overwritten with an empty snapshot.
    failCap = true;
    await withClock(Clock.fixed(t0.add(const Duration(minutes: 15))), () async {
      final warnings = await service.fetchWarnings(lat: 52.09, lon: 5.12);
      expect(warnings, hasLength(1));
      expect(warnings.single.id, 'w1');
    });
  });

  test('keeps downloaded alert when a sibling alert returns 503 on empty cache', () async {
    final t0 = DateTime.utc(2026, 12, 24, 12);
    const poly = '51.9,4.8 51.9,5.5 52.3,5.5 52.3,4.8 51.9,4.8';
    final client = MockClient((request) async {
      if (request.url == KnmiWarningsService.feedUri) {
        return http.Response('''<?xml version="1.0" encoding="UTF-8"?>
<feed xmlns="http://www.w3.org/2005/Atom" xmlns:cap="urn:oasis:names:tc:emergency:cap:1.2">
  <entry>
    <cap:severity>Extreme</cap:severity>
    <link type="application/cap+xml" href="https://feeds.meteoalarm.org/api/v1/warnings/feeds-netherlands/red"/>
  </entry>
  <entry>
    <cap:severity>Moderate</cap:severity>
    <link type="application/cap+xml" href="https://feeds.meteoalarm.org/api/v1/warnings/feeds-netherlands/yellow"/>
  </entry>
</feed>''', 200);
      }
      if (request.url.pathSegments.last == 'red') {
        return http.Response(
          _capXml(
            id: 'red-1',
            level: '4; red; Extreme',
            type: '1; Wind',
            headline: 'Severe storm',
            onset: '2026-12-24T11:00:00Z',
            expires: '2026-12-24T20:00:00Z',
            polygon: poly,
          ),
          200,
        );
      }
      return http.Response('Service Unavailable', 503);
    });

    final service = KnmiWarningsService(httpClient: client, isWeb: false);
    await withClock(Clock.fixed(t0), () async {
      final warnings = await service.fetchWarnings(lat: 52.09, lon: 5.12);
      expect(warnings.map((w) => w.id).toList(), ['red-1']);
    });
  });

  test('merges newly downloaded red alert with cached yellow alert on partial 503', () async {
    final t0 = DateTime.utc(2026, 12, 24, 12);
    const poly = '51.9,4.8 51.9,5.5 52.3,5.5 52.3,4.8 51.9,4.8';
    var includeRedAndFailYellow = false;

    final client = MockClient((request) async {
      if (request.url == KnmiWarningsService.feedUri) {
        return http.Response('''<?xml version="1.0" encoding="UTF-8"?>
<feed xmlns="http://www.w3.org/2005/Atom" xmlns:cap="urn:oasis:names:tc:emergency:cap:1.2">
  ${includeRedAndFailYellow ? '''
  <entry>
    <cap:severity>Extreme</cap:severity>
    <link type="application/cap+xml" href="https://feeds.meteoalarm.org/api/v1/warnings/feeds-netherlands/red"/>
  </entry>''' : ''}
  <entry>
    <cap:severity>Moderate</cap:severity>
    <link type="application/cap+xml" href="https://feeds.meteoalarm.org/api/v1/warnings/feeds-netherlands/yellow"/>
  </entry>
</feed>''', 200);
      }
      return switch (request.url.pathSegments.last) {
        'red' => http.Response(
          _capXml(
            id: 'red-1',
            level: '4; red; Extreme',
            type: '1; Wind',
            headline: 'Severe storm',
            onset: '2026-12-24T11:00:00Z',
            expires: '2026-12-24T20:00:00Z',
            polygon: poly,
          ),
          200,
        ),
        'yellow' when !includeRedAndFailYellow => http.Response(
          _capXml(
            id: 'yellow-1',
            level: '2; yellow; Moderate',
            type: '4; Fog',
            headline: 'Dense fog',
            onset: '2026-12-24T11:00:00Z',
            expires: '2026-12-24T20:00:00Z',
            polygon: poly,
          ),
          200,
        ),
        _ => http.Response('Service Unavailable', 503),
      };
    });

    final service = KnmiWarningsService(httpClient: client, isWeb: false);
    await withClock(Clock.fixed(t0), () async {
      final first = await service.fetchWarnings(lat: 52.09, lon: 5.12);
      expect(first.map((w) => w.id).toList(), ['yellow-1']);
    });

    includeRedAndFailYellow = true;
    await withClock(Clock.fixed(t0.add(const Duration(minutes: 15))), () async {
      final merged = await service.fetchWarnings(lat: 52.09, lon: 5.12);
      expect(merged.map((w) => w.id).toList(), ['red-1', 'yellow-1']);
    });

    // Partial failure sets immediate cache expiry so the next call retries.
    includeRedAndFailYellow = false;
    await withClock(Clock.fixed(t0.add(const Duration(minutes: 16))), () async {
      final retried = await service.fetchWarnings(lat: 52.09, lon: 5.12);
      expect(retried.map((w) => w.id).toList(), ['yellow-1']);
    });
  });
}
