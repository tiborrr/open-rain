import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_weather/domain/models/weather_models.dart';
import 'package:flutter_weather/l10n/l10n.dart';
import 'package:flutter_weather/services/rain_forecast_analyzer.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';

void main() {
  setUpAll(initializeDateFormatting);

  group('RainForecastAnalyzer.analyze', () {
    // Anchor "now" to an aligned 15-min boundary so the grid math is easy
    // to read: t0 = now, t1 = now+15m, t2 = now+30m, ...
    final now = DateTime.utc(2026, 4, 20, 12);
    // Values are mm/h, like MinutelyForecast.precipitation; the threshold is
    // 0.4 mm/h (0.1 mm in a 15-min bucket).
    MinutelyForecast forecastFrom(List<double> precip) {
      final times = List<DateTime>.generate(
        precip.length,
        (i) => now.add(Duration(minutes: 15 * i)),
      );
      return MinutelyForecast(times: times, precipitation: precip);
    }

    test('returns null when all future buckets are dry', () {
      final forecast = RainForecastAnalyzer.analyze(
        minutely: forecastFrom([0.0, 0.0, 0.0, 0.0]),
        nowUtc: now,
      );
      expect(forecast, isNull);
    });

    test('returns null when it is already raining right now', () {
      final forecast = RainForecastAnalyzer.analyze(
        minutely: forecastFrom([2.0, 2.0, 0.0, 0.0]),
        nowUtc: now.add(const Duration(minutes: 5)),
      );
      expect(forecast, isNull);
    });

    test('ignores rain that starts beyond the 30-min lookahead', () {
      // Rain only at t+45m, which is past the 30-minute lookahead.
      final forecast = RainForecastAnalyzer.analyze(
        minutely: forecastFrom([0.0, 0.0, 0.0, 8.0]),
        nowUtc: now,
      );
      expect(forecast, isNull);
    });

    test('fires for rain starting within 30 minutes', () {
      // Dry at t0 (covers now), wet at t+15m for two buckets, dry after.
      final forecast = RainForecastAnalyzer.analyze(
        minutely: forecastFrom([0.0, 1.2, 0.8, 0.0]),
        nowUtc: now,
      );
      expect(forecast, isNotNull);
      expect(forecast!.startUtc, now.add(const Duration(minutes: 15)));
      expect(forecast.untilStart, const Duration(minutes: 15));
      expect(forecast.duration, const Duration(minutes: 30));
    });

    test('duration covers contiguous wet buckets only', () {
      // 3 contiguous wet buckets starting at t+15m, then a dry bucket, then
      // more rain that should NOT extend the duration.
      final forecast = RainForecastAnalyzer.analyze(
        minutely: forecastFrom([0.0, 1.6, 1.6, 1.6, 0.0, 2.0]),
        nowUtc: now,
      );
      expect(forecast, isNotNull);
      expect(forecast!.duration, const Duration(minutes: 45));
    });

    test('sub-threshold precipitation is treated as dry', () {
      final forecast = RainForecastAnalyzer.analyze(
        minutely: forecastFrom([0.0, 0.2, 0.36, 0.0]),
        nowUtc: now,
      );
      expect(forecast, isNull);
    });

    test('a notification names snow and ice', () {
      final l10n = lookupAppLocalizations(const Locale('en'));
      final rain = forecastFrom([0.0, 0.0, 1.0]);
      String clock(int minutes) => DateFormat.Hm().format(
        now.add(Duration(minutes: minutes)).toLocal(),
      );
      for (final (type, title) in [
        (PrecipitationType.rain, 'Light rain from ${clock(30)}'),
        (PrecipitationType.snow, 'Light snow from ${clock(30)}'),
        (PrecipitationType.ice, 'Light freezing rain from ${clock(30)}'),
      ]) {
        final forecast = RainForecastAnalyzer.analyze(
          minutely: MinutelyForecast(
            times: rain.times,
            precipitation: rain.precipitation,
            types: List.filled(3, type),
          ),
          nowUtc: now,
        );
        expect(
          rainNotificationTitle(l10n, forecast!, alwaysUse24Hour: true),
          title,
        );
        // The forecast ends before the rain does.
        expect(
          rainNotificationBody(l10n, forecast),
          endsWith('Expected to last at least 15 min.'),
        );
      }
    });

    test('returns null on empty forecast', () {
      final forecast = RainForecastAnalyzer.analyze(
        minutely: MinutelyForecast(times: const [], precipitation: const []),
        nowUtc: now,
      );
      expect(forecast, isNull);
    });
  });
}
