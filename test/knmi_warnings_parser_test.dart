import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_weather/domain/models/knmi_warning.dart';
import 'package:flutter_weather/services/knmi_warnings_parser.dart';

void main() {
  group('KnmiWarningsParser.parseAtomFeed', () {
    final now = DateTime.utc(2026, 12, 24, 18);

    test('deduplicates CAP links and filters inactive/untrusted entries', () {
      const xml = '''<?xml version="1.0" encoding="UTF-8"?>
<feed xmlns="http://www.w3.org/2005/Atom" xmlns:cap="urn:oasis:names:tc:emergency:cap:1.2">
  <entry>
    <cap:status>Actual</cap:status>
    <cap:message_type>Update</cap:message_type>
    <cap:severity>Moderate</cap:severity>
    <cap:expires>2026-12-25T16:00:00+00:00</cap:expires>
    <link type="application/cap+xml" href="https://feeds.meteoalarm.org/api/v1/warnings/feeds-netherlands/aaa"/>
  </entry>
  <entry>
    <cap:status>Actual</cap:status>
    <cap:message_type>Update</cap:message_type>
    <cap:severity>Moderate</cap:severity>
    <cap:expires>2026-12-25T16:00:00+00:00</cap:expires>
    <link type="application/cap+xml" href="https://feeds.meteoalarm.org/api/v1/warnings/feeds-netherlands/aaa"/>
  </entry>
  <entry>
    <cap:status>Test</cap:status>
    <cap:message_type>Alert</cap:message_type>
    <cap:severity>Severe</cap:severity>
    <cap:expires>2026-12-25T16:00:00+00:00</cap:expires>
    <link type="application/cap+xml" href="https://feeds.meteoalarm.org/api/v1/warnings/feeds-netherlands/test"/>
  </entry>
  <entry>
    <cap:status>Actual</cap:status>
    <cap:message_type>Cancel</cap:message_type>
    <cap:severity>Severe</cap:severity>
    <cap:expires>2026-12-25T16:00:00+00:00</cap:expires>
    <link type="application/cap+xml" href="https://feeds.meteoalarm.org/api/v1/warnings/feeds-netherlands/cancel"/>
  </entry>
  <entry>
    <cap:status>Actual</cap:status>
    <cap:message_type>Alert</cap:message_type>
    <cap:severity>Minor</cap:severity>
    <cap:expires>2026-12-25T16:00:00+00:00</cap:expires>
    <link type="application/cap+xml" href="https://feeds.meteoalarm.org/api/v1/warnings/feeds-netherlands/green"/>
  </entry>
  <entry>
    <cap:status>Actual</cap:status>
    <cap:message_type>Alert</cap:message_type>
    <cap:severity>Severe</cap:severity>
    <cap:expires>2026-12-24T17:00:00+00:00</cap:expires>
    <link type="application/cap+xml" href="https://feeds.meteoalarm.org/api/v1/warnings/feeds-netherlands/expired"/>
  </entry>
  <entry>
    <cap:status>Actual</cap:status>
    <cap:message_type>Alert</cap:message_type>
    <cap:severity>Severe</cap:severity>
    <cap:expires>2026-12-25T16:00:00+00:00</cap:expires>
    <link type="application/cap+xml" href="https://evil.example/cap.xml"/>
  </entry>
  <entry>
    <cap:status>Actual</cap:status>
    <cap:message_type>Alert</cap:message_type>
    <cap:severity>Extreme</cap:severity>
    <cap:expires>2026-12-25T16:00:00+00:00</cap:expires>
    <link type="application/cap+xml" href="https://feeds.meteoalarm.org/api/v1/warnings/feeds-netherlands/bbb"/>
  </entry>
</feed>''';

      final uris = KnmiWarningsParser.parseAtomFeed(xml, nowUtc: now);
      // Sorted by severity descending: Extreme (bbb) before Moderate (aaa).
      expect(uris.map((u) => u.path).toList(), [
        '/api/v1/warnings/feeds-netherlands/bbb',
        '/api/v1/warnings/feeds-netherlands/aaa',
      ]);
    });
  });

  group('KnmiWarningsParser.parseCapAlert', () {
    test('parses real KNMI bilingual CAP alert and filters empty instructions', () {
      const capXml = '''<?xml version="1.0" encoding="utf-8" standalone="yes" ?>
<alert xmlns="urn:oasis:names:tc:emergency:cap:1.2">
  <identifier>2.49.0.0.528.0.NL.20261224161244.hook_9</identifier>
  <sender>noreply@knmi.nl</sender>
  <sent>2026-12-24T16:12:44+00:00</sent>
  <status>Actual</status>
  <msgType>Update</msgType>
  <scope>Public</scope>
  <info>
    <language>en-GB</language>
    <event>Moderate Wind</event>
    <severity>Moderate</severity>
    <onset>2026-12-23T02:45:14+00:00</onset>
    <expires>2026-12-25T16:12:43+00:00</expires>
    <headline>Chance of wind</headline>
    <description>SW-6 expected along the coast.</description>
    <instruction>No instructions available</instruction>
    <web>https://www.knmi.nl/nederland-nu/weer/waarschuwingen</web>
    <parameter>
      <valueName>awareness_level</valueName>
      <value>2; yellow; Moderate</value>
    </parameter>
    <parameter>
      <valueName>awareness_type</valueName>
      <value>1; Wind</value>
    </parameter>
    <area>
      <areaDesc>Hook of Holland</areaDesc>
      <polygon>51.85,3.00 51.85,3.00 51.85,4.10 52.25,4.10 52.25,3.00 51.85,3.00</polygon>
    </area>
  </info>
  <info>
    <language>nl-NL</language>
    <event>Matige Wind</event>
    <severity>Moderate</severity>
    <onset>2026-12-23T02:45:14+00:00</onset>
    <expires>2026-12-25T16:12:43+00:00</expires>
    <headline>Kans op wind</headline>
    <description>ZW-6 verwacht langs de kust.</description>
    <instruction>Geen instructies beschikbaar</instruction>
    <web>https://www.knmi.nl/nederland-nu/weer/waarschuwingen</web>
    <parameter>
      <valueName>awareness_level</valueName>
      <value>2; yellow; Moderate</value>
    </parameter>
    <parameter>
      <valueName>awareness_type</valueName>
      <value>1; Wind</value>
    </parameter>
    <area>
      <areaDesc>Hoek van Holland</areaDesc>
      <polygon>51.85,3.00 51.85,3.00 51.85,4.10 52.25,4.10 52.25,3.00 51.85,3.00</polygon>
    </area>
  </info>
</alert>''';

      final cap = KnmiWarningsParser.parseCapAlert(capXml);
      expect(cap, isNotNull);

      final inside = cap!.matchLocation(
        52.00,
        3.50,
        nowUtc: DateTime.utc(2026, 12, 24, 18),
      );
      expect(inside, isNotNull);
      expect(inside!.level, KnmiWarningLevel.yellow);
      expect(inside.phenomenon, KnmiWarningPhenomenon.wind);
      // expires is sent + 24h - 1s (open-ended rolling message expiry).
      expect(inside.hasExplicitEnd, isFalse);
      expect(inside.webUrl, 'https://www.knmi.nl/nederland-nu/weer/waarschuwingen');
      expect(inside.textFor('nl')?.headline, 'Kans op wind');
      expect(inside.textFor('nl')?.areaName, 'Hoek van Holland');
      expect(inside.textFor('nl')?.instruction, isNull);
      expect(inside.textFor('en')?.headline, 'Chance of wind');
      expect(inside.textFor('en')?.areaName, 'Hook of Holland');
      expect(inside.textFor('en')?.instruction, isNull);
      expect(inside.textFor('de')?.headline, 'Chance of wind');

      // Outside polygon (Utrecht)
      expect(
        cap.matchLocation(
          52.09,
          5.12,
          nowUtc: DateTime.utc(2026, 12, 24, 18),
        ),
        isNull,
      );

      // Expired
      expect(
        cap.matchLocation(
          52.00,
          3.50,
          nowUtc: DateTime.utc(2026, 12, 25, 17),
        ),
        isNull,
      );

      // JSON roundtrip preserves matching
      final roundtrip = KnmiCapAlert.tryFromJson(cap.toJson());
      expect(
        roundtrip?.matchLocation(
          52.00,
          3.50,
          nowUtc: DateTime.utc(2026, 12, 24, 18),
        ),
        inside,
      );
    });

    test('ignores green/level 1 warnings, cancels, and untrusted web URLs', () {
      const greenCap = '''<?xml version="1.0" encoding="utf-8"?>
<alert xmlns="urn:oasis:names:tc:emergency:cap:1.2">
  <identifier>green-1</identifier>
  <status>Actual</status>
  <msgType>Alert</msgType>
  <scope>Public</scope>
  <info>
    <language>en-GB</language>
    <severity>Moderate</severity>
    <expires>2026-12-25T16:00:00Z</expires>
    <parameter>
      <valueName>awareness_level</valueName>
      <value>1; green; Minor</value>
    </parameter>
    <area>
      <polygon>51.0,4.0 51.0,6.0 53.0,6.0 53.0,4.0 51.0,4.0</polygon>
    </area>
  </info>
</alert>''';
      expect(KnmiWarningsParser.parseCapAlert(greenCap), isNull);

      const nonKnmiLink = '''<?xml version="1.0" encoding="utf-8"?>
<alert xmlns="urn:oasis:names:tc:emergency:cap:1.2">
  <identifier>orange-1</identifier>
  <status>Actual</status>
  <msgType>Alert</msgType>
  <scope>Public</scope>
  <info>
    <language>en-GB</language>
    <expires>2026-12-25T16:00:00Z</expires>
    <headline>Storm</headline>
    <instruction>Watch out for other road users. | Use the correct lights.</instruction>
    <web>https://evil.example/phish</web>
    <parameter>
      <valueName>awareness_level</valueName>
      <value>3; orange; Severe</value>
    </parameter>
    <parameter>
      <valueName>awareness_type</valueName>
      <value>3; Thunderstorm</value>
    </parameter>
    <area>
      <polygon>51.0,4.0 51.0,6.0 53.0,6.0 53.0,4.0 51.0,4.0</polygon>
    </area>
  </info>
</alert>''';
      final parsed = KnmiWarningsParser.parseCapAlert(nonKnmiLink);
      final warning = parsed?.matchLocation(
        52.0,
        5.0,
        nowUtc: DateTime.utc(2026, 12, 24, 18),
      );
      expect(warning?.level, KnmiWarningLevel.orange);
      expect(warning?.phenomenon, KnmiWarningPhenomenon.thunderstorm);
      expect(warning?.hasExplicitEnd, isTrue);
      expect(
        warning?.textFor('en')?.instruction,
        'Watch out for other road users.\nUse the correct lights.',
      );
      expect(warning?.webUrl, isNull);
    });

    test('preserves unknown UK senderName instead of overriding with default', () {
      const capXml = '''<?xml version="1.0" encoding="utf-8"?>
<alert xmlns="urn:oasis:names:tc:emergency:cap:1.2">
  <identifier>uk-sepa-1</identifier>
  <status>Actual</status>
  <msgType>Alert</msgType>
  <scope>Public</scope>
  <info>
    <language>en-GB</language>
    <onset>2026-12-24T11:00:00Z</onset>
    <expires>2026-12-25T16:00:00Z</expires>
    <senderName>SEPA</senderName>
    <headline>Flood warning</headline>
    <parameter>
      <valueName>awareness_level</valueName>
      <value>2; yellow; Moderate</value>
    </parameter>
    <parameter>
      <valueName>awareness_type</valueName>
      <value>12; Flooding</value>
    </parameter>
    <area>
      <areaDesc>Scotland</areaDesc>
      <polygon>55.0,-4.0 55.0,-2.0 57.0,-2.0 57.0,-4.0 55.0,-4.0</polygon>
    </area>
  </info>
</alert>''';
      final parsed = KnmiWarningsParser.parseCapAlert(
        capXml,
        allowedWebHosts: const {'metoffice.gov.uk', 'gov.uk'},
        defaultIssuer: 'Met Office',
      );
      final warning = parsed?.matchLocation(
        56.0,
        -3.0,
        nowUtc: DateTime.utc(2026, 12, 24, 18),
      );
      expect(warning?.displayIssuer, 'SEPA');
    });
  });

  group('KnmiWarningsParser.pointInPolygon', () {
    test('handles concave polygon accurately', () {
      // C-shaped concave polygon
      const concave = [
        (0.0, 0.0),
        (0.0, 4.0),
        (1.0, 4.0),
        (1.0, 1.0),
        (3.0, 1.0),
        (3.0, 4.0),
        (4.0, 4.0),
        (4.0, 0.0),
        (0.0, 0.0),
      ];
      expect(KnmiWarningsParser.pointInPolygon(0.5, 2.0, concave), isTrue);
      expect(KnmiWarningsParser.pointInPolygon(2.0, 0.5, concave), isTrue);
      // Inside the hollow notch of the C
      expect(KnmiWarningsParser.pointInPolygon(2.0, 2.5, concave), isFalse);
      // Outside bounding box
      expect(KnmiWarningsParser.pointInPolygon(5.0, 2.0, concave), isFalse);
    });
  });
}
