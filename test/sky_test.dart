import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_weather/domain/models/rain_outlook.dart';
import 'package:flutter_weather/domain/models/weather_models.dart';
import 'package:flutter_weather/utils/sky_scene.dart';
import 'package:flutter_weather/utils/sun_path.dart';
import 'package:flutter_weather/utils/weather_utils.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fakes.dart';

void main() {
  test('white text is readable on every sky', () {
    for (final light in SkyLight.values) {
      for (final cover in [null, ...SkyCover.values]) {
        for (final color in SkyScene(light: light, cover: cover).colors) {
          // The small texts let a little of the sky through.
          final text = Color.alphaBlend(
            Colors.white.withValues(alpha: 0.92),
            color,
          );
          final contrast =
              (text.computeLuminance() + 0.05) /
              (color.computeLuminance() + 0.05);
          expect(
            contrast,
            greaterThanOrEqualTo(4.5),
            reason: '$light $cover $color',
          );
        }
      }
    }
  });

  test('the sun that sets after midnight still lights the sky', () {
    // Far north in May: the sun sets at 0:50 and rises at 4:00.
    final day = DateTime.utc(2026, 5, 16);
    final weather = fakeWeather();
    SkyLight lightAt(Duration time) => SkyScene.from(
      weather.copyWith(
        daily: DailyForecast(
          times: [day],
          maxTemps: const [9],
          minTemps: const [3],
          weatherCodes: const [0],
          details: [
            DayDetails(
              sunrise: day.add(const Duration(hours: 4)),
              sunset: day.add(const Duration(hours: 24, minutes: 50)),
            ),
          ],
        ),
      ),
      outlook: RainOutlook.from(weather.minutely, day),
      nowUtc: day.add(time),
    ).light;

    expect(lightAt(const Duration(minutes: 5)), SkyLight.day);
    expect(lightAt(const Duration(minutes: 50)), SkyLight.twilight);
    expect(lightAt(const Duration(hours: 2)), SkyLight.night);
    expect(lightAt(const Duration(hours: 4)), SkyLight.twilight);
    expect(lightAt(const Duration(hours: 23)), SkyLight.day);
  });

  test('a few drops fall in the sky too, whatever comes later', () {
    final now = DateTime.now().toUtc();
    SkyScene sceneOf(List<double> rain, {double temperature = 8}) {
      final weather = fakeWeather(rain: rain, temperature: temperature);
      return SkyScene.from(
        weather,
        outlook: RainOutlook.from(weather.minutely, now),
        nowUtc: now,
      );
    }

    // Drops until the rain starts, and drops only.
    for (final rain in [
      [0.2, 0.2, 0.2, 0.2, 1.0, 1.0],
      [0.2, 0.2, 0.0, 0.0],
    ]) {
      expect(sceneOf(rain).falling, PrecipitationType.rain);
      expect(sceneOf(rain).hasOnlyDrops, isTrue);
    }
    expect(
      sceneOf([0.2, 0.2, 0, 0], temperature: -3).falling,
      PrecipitationType.snow,
    );
    expect(sceneOf([0, 0, 0.2, 1]).falling, isNull, reason: 'not yet');
    expect(sceneOf([1, 1, 0.2, 0.2]).hasOnlyDrops, isFalse);
  });

  group('SunPath', () {
    final winter = SunPath(
      sunrise: DateTime.utc(2026, 12, 21, 7, 45),
      sunset: DateTime.utc(2026, 12, 21, 15, 31),
    );

    test(
      'is highest at noon and at the horizon when the sun rises or sets',
      () {
        final noon = winter.sunrise.add(winter.daylight ~/ 2);
        expect(winter.positionOf(noon), closeTo(0.5, 1e-6));
        expect(winter.heightAt(0.5), closeTo(1, 1e-6));
        for (final time in [winter.sunrise, winter.sunset]) {
          expect(winter.heightAt(winter.positionOf(time)), closeTo(0, 1e-3));
        }
        expect(winter.heightAt(0), lessThan(0));
      },
    );

    test('knows how much of the day is over, and nothing at night', () {
      expect(winter.progressAt(winter.sunrise), 0);
      expect(winter.progressAt(DateTime.utc(2026, 12, 21, 11, 38)), 0.5);
      expect(winter.progressAt(winter.sunset), isNull);
    });

    test('a time after midnight stays on the path', () {
      // In summer time noon is late: 0:30 is still the evening for the sun.
      final late = winter.positionOf(DateTime.utc(2026, 12, 22, 5));
      expect(late, inInclusiveRange(0, 1));
    });

    test('there is no path when the sun does not rise', () {
      expect(const DayDetails().sunPath, isNull);
    });
  });

  test('the dew point is the temperature at 100% and lower in dry air', () {
    expect(WeatherUtils.dewPoint(12, 100), closeTo(12, 0.01));
    expect(WeatherUtils.dewPoint(20, 50), closeTo(9.3, 0.1));
  });
}
