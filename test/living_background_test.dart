import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_weather/domain/models/weather_models.dart';
import 'package:flutter_weather/l10n/l10n.dart';
import 'package:flutter_weather/theme.dart';
import 'package:flutter_weather/utils/weather_units.dart';
import 'package:flutter_weather/widgets/living_background.dart';
import 'package:flutter_weather/widgets/sun_tile.dart';
import 'package:flutter_weather/widgets/weather_tiles.dart';
import 'package:flutter_weather/widgets/wind_painter.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<void> pump(
    WidgetTester tester, {
    double speed = 18,
    double above = 0,
    bool noAnimations = false,
    bool lessMotion = false,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: MediaQuery(
          data: MediaQueryData(
            size: const Size(800, 600),
            disableAnimations: noAnimations,
            reduceMotion: lessMotion,
          ),
          child: SingleChildScrollView(
            child: Column(
              children: [
                SizedBox(height: above),
                SizedBox(
                  height: 150,
                  child: WindTile(
                    direction: WindDirection.sw,
                    speed: speed,
                    gust: 34,
                    units: WeatherUnits.metric,
                  ),
                ),
                const SizedBox(height: 2000),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  bool isMoving(WidgetTester tester) =>
      tester.state<LivingClockState>(find.byType(LivingClock)).isMoving;

  testWidgets('the wind moves only while it is on the screen', (tester) async {
    await pump(tester, above: 900);
    expect(isMoving(tester), isFalse);

    final page = tester.state<ScrollableState>(find.byType(Scrollable));
    page.position.jumpTo(600);
    await tester.pump();
    expect(isMoving(tester), isTrue);

    page.position.jumpTo(1500);
    await tester.pump();
    expect(isMoving(tester), isFalse);
    expect(tester.binding.hasScheduledFrame, isFalse, reason: 'costs nothing');
  });

  testWidgets('it stands still without wind and with less motion', (
    tester,
  ) async {
    await pump(tester, speed: 0);
    expect(isMoving(tester), isFalse);
    await pump(tester);
    expect(isMoving(tester), isTrue);
    await pump(tester, noAnimations: true);
    expect(isMoving(tester), isFalse, reason: 'Android');
    await pump(tester);
    expect(isMoving(tester), isTrue);
    await pump(tester, lessMotion: true);
    expect(isMoving(tester), isFalse, reason: 'iOS');
  });

  testWidgets('text is readable on the wind, also on a streak', (tester) async {
    for (final theme in [AppTheme.lightTheme, AppTheme.darkTheme]) {
      final isDark = theme.brightness == Brightness.dark;
      final text = theme.colorScheme.onSurface.computeLuminance();
      for (final sky in WindPainter.skyColors(isDark: isDark)) {
        for (final under in [
          sky,
          Color.alphaBlend(WindPainter.streakColor(isDark: isDark), sky),
        ]) {
          final other = under.computeLuminance();
          final contrast =
              (math.max(text, other) + 0.05) / (math.min(text, other) + 0.05);
          expect(contrast, greaterThanOrEqualTo(4.5), reason: '$isDark $under');
        }
      }
    }
  });

  test('the times are readable on the land, at any hour', () {
    for (var minutes = -120.0; minutes < 300; minutes += 5) {
      final sky = SunScenePainter.skyColors(minutes);
      for (final color in [sky.first, SunScenePainter.landColors(sky).last]) {
        expect(
          1.05 / (color.computeLuminance() + 0.05),
          greaterThanOrEqualTo(4.5),
          reason: '$minutes',
        );
      }
    }
  });
}
