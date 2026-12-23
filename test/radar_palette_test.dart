import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_weather/utils/radar_palette.dart';
import 'package:material_ui/material_ui.dart';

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
}
