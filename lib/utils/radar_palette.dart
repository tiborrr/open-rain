import 'dart:typed_data';
import 'dart:ui' show Brightness, Color;

import 'png_palette.dart';

/// The radar's colours on the map.
///
/// KNMI draws rain in white, greys, pink, red and black, which the map hides.
/// Each of those gets a colour that stands out more the heavier the rain is:
/// darker on the light map, brighter on the dark one. The legend uses the same
/// colours.
enum RadarPalette {
  /// Pale blue, blue, dark blue, purple, red, maroon.
  light([
    Color(0xFFA0E1FA),
    Color(0xFF55A8EE),
    Color(0xFF1A5BC4),
    Color(0xFFA32BB5),
    Color(0xFFE0182D),
    Color(0xFF5C0011),
  ]),

  /// Deep blue, blue, light blue, purple, red, yellow.
  dark([
    Color(0xFF17459B),
    Color(0xFF2A6CD8),
    Color(0xFF5AA5FF),
    Color(0xFFC862E0),
    Color(0xFFFF4B4B),
    Color(0xFFFFE34D),
  ]),

  /// RainViewer Universal Blue (scheme 2), matched to Marshall-Palmer dBZ steps.
  universalBlue([
    Color(0xFFCEC087),
    Color(0xFF88DDEE),
    Color(0xFF0088BF),
    Color(0xFF005180),
    Color(0xFFFFB700),
    Color(0xFFE62800),
  ]);

  const RadarPalette(this._colors);

  static RadarPalette of(Brightness brightness) =>
      brightness == Brightness.dark ? dark : light;

  /// KNMI's colour from each intensity (mm/h) up. Source: the legend of the
  /// layer `precipitation_nowcast` (WMS `GetLegendGraphic`).
  static const _knmiColors = [
    (0.1, 0xFFFFFF),
    (0.3, 0xAAAAAA),
    (1.0, 0x555555),
    (3.0, 0xFF8080),
    (10.0, 0xFF0000),
    (30.0, 0x000000),
  ];

  /// For each of [_knmiColors].
  final List<Color> _colors;

  /// Each colour on the map with the intensity (mm/h) it starts at.
  List<(double, Color)> get legend => [
    for (final (i, (from, _)) in _knmiColors.indexed) (from, _colors[i]),
  ];

  /// The colour on the map of [mmPerHour], which is at least drizzle.
  Color colorOf(double mmPerHour) =>
      legend.lastWhere((c) => mmPerHour >= c.$1, orElse: () => legend.first).$2;

  /// One of KNMI's images in these colours.
  Uint8List apply(Uint8List png) => recolorPng(png, (r, g, b) {
    final index = _knmiColors.indexWhere(
      (c) => c.$2 == (r << 16 | g << 8 | b),
    );
    if (index < 0) return (r, g, b);
    final color = _colors[index].toARGB32();
    return (color >> 16 & 0xFF, color >> 8 & 0xFF, color & 0xFF);
  });
}
