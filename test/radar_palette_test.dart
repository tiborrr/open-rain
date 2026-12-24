import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_weather/utils/radar_palette.dart';
import 'package:material_ui/material_ui.dart';

import 'support/canned_weather.dart';

void main() {
  test('every rain intensity stands out from the map and the others', () {
    // Positron's land and water, and the same after the dark theme's filter.
    const maps = {
      Brightness.light: [Color(0xFFF2F3F0), Color(0xFFC2C8CA)],
      Brightness.dark: [Color(0xFF1E2428), Color(0xFF1D3856)],
    };
    double distance(Color a, Color b) =>
        ((a.r - b.r).abs() + (a.g - b.g).abs() + (a.b - b.b).abs()) * 255;

    for (final MapEntry(key: brightness, value: map) in maps.entries) {
      final colors = [
        for (final (_, color) in RadarPalette.of(brightness).legend) color,
      ];
      for (final (i, color) in colors.indexed) {
        for (final other in [...map, ...colors.skip(i + 1)]) {
          expect(
            distance(color, other),
            greaterThan(60),
            reason: '$brightness: $color and $other look alike',
          );
        }
      }
    }
  });

  test('heavier rain never looks like lighter rain', () {
    double brightness(Color c) => c.computeLuminance();
    for (final (palette, sign) in [
      (RadarPalette.light, -1),
      (RadarPalette.dark, 1),
    ]) {
      final colors = [for (final (_, c) in palette.legend) brightness(c)];
      // The heaviest rain stands out most: darkest on the light map,
      // brightest on the dark one.
      expect(
        colors.last * sign,
        colors.map((b) => b * sign).reduce(math.max),
      );
    }
  });

  test('an image gets the colours of the legend', () async {
    final png = CannedServer(CannedWeather.rain).radarImage();
    final codec = await ui.instantiateImageCodec(
      RadarPalette.light.apply(png),
    );
    final pixels = await (await codec.getNextFrame()).image.toByteData();
    final colors = {
      for (var i = 0; i < pixels!.lengthInBytes; i += 4)
        if (pixels.getUint8(i + 3) > 0) pixels.getUint32(i) >> 8,
    };
    expect(colors, {
      for (final (_, c) in RadarPalette.light.legend.take(5))
        c.toARGB32() & 0xFFFFFF,
    });
  });
}
