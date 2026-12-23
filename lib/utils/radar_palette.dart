import 'dart:ui' show Brightness;

import 'package:flutter/painting.dart';

/// The radar's colours on the map.
///
/// KNMI draws rain in white, greys, pink, red and black, which the map hides.
/// A colour matrix turns those into blues for light rain and red for heavy
/// rain. The legend uses the same matrix, so it always matches the map.
class RadarPalette {
  const RadarPalette._(this._matrix);

  static RadarPalette of(Brightness brightness) =>
      brightness == Brightness.dark ? _dark : _light;

  /// KNMI's colour from each intensity (mm/h) up. Source: the legend of the
  /// layer `precipitation_nowcast` (WMS `GetLegendGraphic`).
  static const _knmiColors = [
    (0.1, Color(0xFFFFFFFF)),
    (0.3, Color(0xFFAAAAAA)),
    (1.0, Color(0xFF555555)),
    (3.0, Color(0xFFFF8080)),
    (10.0, Color(0xFFFF0000)),
    (30.0, Color(0xFF000000)),
  ];

  // Pale blue, blue, dark blue, pink, red, navy.
  static const _light = RadarPalette._([
    1.02, -0.08, 0, 0, -60, //
    -0.04, 0.98, 0, 0, 10, //
    -0.47, 0.94, 0, 0, 160, //
    0, 0, 0, 1, 0, //
  ]);

  // Deep blue, blue, light blue, purple, red, near white.
  static const _dark = RadarPalette._([
    0.294, -1, 0, 0, 180, //
    -0.706, 0, 0, 0, 250, //
    -0.745, 0.451, 0, 0, 280, //
    0, 0, 0, 1, 0, //
  ]);

  final List<double> _matrix;

  ColorFilter get filter => ColorFilter.matrix(_matrix);

  /// Each colour on the map with the intensity (mm/h) it starts at.
  List<(double, Color)> get legend => [
    for (final (from, color) in _knmiColors) (from, _apply(color)),
  ];

  Color _apply(Color color) {
    int channel(int row) {
      final m = _matrix.sublist(row * 5, row * 5 + 5);
      final value =
          (m[0] * color.r + m[1] * color.g + m[2] * color.b) * 255 + m[4];
      return value.round().clamp(0, 255);
    }

    return Color.fromARGB(255, channel(0), channel(1), channel(2));
  }
}
