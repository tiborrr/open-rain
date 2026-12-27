import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_weather/domain/models/radar_frame.dart';
import 'package:flutter_weather/domain/models/weather_models.dart';
import 'package:flutter_weather/services/composite_radar_provider.dart';
import 'package:flutter_weather/services/knmi_service.dart';
import 'package:flutter_weather/services/rainviewer_service.dart';
import 'package:flutter_weather/utils/knmi_api_client.dart';
import 'package:flutter_weather/utils/radar_palette.dart';
import 'package:flutter_weather/utils/result.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'support/canned_weather.dart';

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  test('routes Netherlands to KNMI and London to RainViewer', () async {
    final now = DateTime.utc(2026, 12, 27, 14, 20);
    final server = CannedServer(CannedWeather.rain, now: () => now);
    final provider = CompositeRadarProvider(
      primary: KNMIService(
        apiClient: KnmiApiClient(httpClient: server.client()),
        now: () => now,
      ),
      fallback: RainViewerService(httpClient: server.client(), now: () => now),
    );
    addTearDown(provider.close);

    // Both Utrecht and London have radar coverage; only NL has point nowcast.
    expect(provider.covers(52.0907, 5.1214), isTrue);
    expect(provider.hasPointNowcast(52.0907, 5.1214), isTrue);
    expect(provider.covers(51.50853, -0.12574), isTrue);
    expect(provider.hasPointNowcast(51.50853, -0.12574), isFalse);

    // Eastern and south-eastern England route to RainViewer rather than KNMI's
    // degraded edge, while northern France stays on KNMI.
    for (final (lat, lon) in [
      (51.58, 0.18), // Romford
      (52.20, 0.12), // Cambridge
      (52.63, 1.30), // Norwich
      (51.28, 1.08), // Canterbury
      (50.85, 0.57), // Hastings
      (50.77, 0.29), // Eastbourne
    ]) {
      expect(provider.covers(lat, lon), isTrue);
      expect(provider.hasPointNowcast(lat, lon), isFalse);
    }
    expect(provider.hasPointNowcast(50.95, 1.85), isTrue); // Calais
    expect(provider.hasPointNowcast(50.72, 1.61), isTrue); // Boulogne

    // Regions without verified radar report no coverage.
    expect(provider.covers(9.06, 7.49), isFalse); // Abuja
    expect(provider.covers(40.71, -74.01), isFalse); // New York

    await withClock(Clock.fixed(now), () async {
      final nlFrames = (await provider.fetchRadarFrames(
        lat: 52.0907,
        lon: 5.1214,
      ) as Ok<List<RadarFrame>>)
          .value;
      expect(nlFrames, isNotEmpty);
      expect(nlFrames.any((f) => !f.isMeasured), isTrue);
      final nlConfig = provider.getLayerConfig(nlFrames.first);
      expect(nlConfig.imageUri, isNotNull);

      final ukFrames = (await provider.fetchRadarFrames(
        lat: 51.50853,
        lon: -0.12574,
      ) as Ok<List<RadarFrame>>)
          .value;
      expect(ukFrames, hasLength(13));
      expect(ukFrames.every((f) => f.isMeasured), isTrue);
      final ukConfig = provider.getLayerConfig(ukFrames.last);
      expect(ukConfig.urlTemplate, contains('tilecache.rainviewer.com'));
      expect(ukConfig.maxNativeZoom, RainViewerService.maxNativeZoom);
      expect(ukConfig.legendPalette, RadarPalette.universalBlue);

      // RainViewer returns null for point series so Open-Meteo is kept.
      final ukSeries = (await provider.fetchPrecipitationSeries(
        lat: 51.50853,
        lon: -0.12574,
        frames: ukFrames,
      ) as Ok<MinutelyForecast?>)
          .value;
      expect(ukSeries, isNull);
    });
  });
}
