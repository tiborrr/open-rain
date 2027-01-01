import 'dart:typed_data';
import 'dart:ui' show Brightness, Color;

import 'png_palette.dart';
import 'rain_intensity_scale.dart';

/// The radar's colours on the map.
///
/// KNMI draws rain in white, greys, pink, red and black, which the map hides.
/// Each of those gets a colour of our own: the heavier the rain, the darker the
/// blue, then purple, red and the darkest red. That holds on the dark map too:
/// people read darker as heavier. The legend uses the same colours.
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

  /// The same order. The lightest blue is not so pale that the map's white
  /// names are lost on it, and the darkest red still shows on the dark map.
  dark([
    Color(0xFF78B8F2),
    Color(0xFF3B84E2),
    Color(0xFF1C4FB5),
    Color(0xFFA32BB5),
    Color(0xFFE0182D),
    Color(0xFF8F0014),
  ]);

  RadarPalette(this._colors);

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

  /// The colours below a rain line, from the baseline (0) to chart height [top]
  /// (1), on the scale of [RainIntensityScale.toChartY].
  ///
  /// Each amount has its colour on the map, but the colours flow into each
  /// other around the amount where the next one starts: over a third of the band
  /// on each side. The middle third keeps the plain colour.
  List<(double, Color)> chartFill(double top) {
    final starts = [
      // The first colour starts at the baseline, so no gap is left there.
      0.0,
      for (final (from, _) in legend.skip(1)) RainIntensityScale.toChartY(from),
    ];
    // The last colour has no end: as if its band is as high as the one below.
    final ends = [...starts.skip(1), 2 * starts.last - starts[starts.length - 2]];
    final stops = [
      for (final (i, color) in _colors.indexed) ...[
        if (i > 0) (starts[i] + (ends[i] - starts[i]) / 3, color),
        (ends[i] - (ends[i] - starts[i]) / 3, color),
      ],
    ];

    final fill = [(0.0, _colors.first)];
    var (lastY, lastColor) = (0.0, _colors.first);
    for (final (y, color) in stops) {
      if (y >= top) {
        final part = (top - lastY) / (y - lastY);
        return [...fill, (1.0, Color.lerp(lastColor, color, part)!)];
      }
      fill.add((y / top, color));
      (lastY, lastColor) = (y, color);
    }
    return [...fill, (1.0, lastColor)];
  }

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
