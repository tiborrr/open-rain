import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_weather/widgets/falling_lanes.dart';
import 'package:flutter_weather/widgets/weather_shapes.dart';

/// Circles that together cover a particle: a drop gets thinner to its tail.
List<(Offset, double)> _circles(FallingParticle p) => p.isSnow
    ? [(p.at, p.radius)]
    : [
        (p.at, p.radius),
        for (var i = 1; i <= 12; i++)
          (
            p.at + const Offset(FallingLanes.slant, -1) * (p.length * i / 12),
            p.radius * (1 - i / 12),
          ),
      ];

void main() {
  const rain = [51, 53, 55, 61, 63, 65, 80, 81, 82, 95, 96, 99];
  const snow = [71, 73, 75, 77, 85, 86];

  test('drops and flakes in an icon never touch', () {
    for (final (code, other) in [
      for (final code in [...rain, ...snow]) (code, null),
      for (final r in rain)
        for (final s in snow) ...[(r, s), (s, r)],
    ]) {
      for (var time = 0.0; time < 40; time += 0.13) {
        final shapes = [
          for (final p in FallingLanes.at(time, code, other: other))
            _circles(p),
        ];
        for (final (i, a) in shapes.indexed) {
          for (final b in shapes.skip(i + 1)) {
            for (final (centerA, radiusA) in a) {
              for (final (centerB, radiusB) in b) {
                if ((centerA - centerB).distance < radiusA + radiusB) {
                  fail('$code and $other touch at $time: $centerA $centerB');
                }
              }
            }
          }
        }
      }
    }
  });

  test('drops do not touch the lightning', () {
    final bolt = WeatherShapes.bolt(FallingLanes.bolt);
    for (var time = 0.0; time < 10; time += 0.01) {
      for (final (center, radius) in FallingLanes.at(
        time,
        95,
      ).expand(_circles)) {
        for (var i = 0; i < 16; i++) {
          final edge = center + Offset.fromDirection(i * math.pi / 8, radius);
          expect(bolt.contains(edge), isFalse, reason: '$edge at $time');
        }
      }
    }
  });

  test('a day with rain and snow always shows both', () {
    for (var time = 0.0; time < 40; time += 0.05) {
      // Below the cloud, and not yet faded away.
      final seen = FallingLanes.at(
        time,
        63,
        other: 73,
      ).where((p) => p.at.dy > 14.5 && p.opacity > 0.4);
      expect(seen.any((p) => p.isSnow), isTrue, reason: 'snow at $time');
      expect(seen.any((p) => !p.isSnow), isTrue, reason: 'rain at $time');
    }
  });
}
