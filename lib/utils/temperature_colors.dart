import 'dart:ui' show Color;

/// The colour of a temperature: blue when it freezes, through green and yellow,
/// to red in a heat wave. The hours and the days use the same.
Color temperatureColor(double celsius) {
  const stops = [
    (-10.0, Color(0xFF6C7BE8)),
    (0.0, Color(0xFF3D9BEA)),
    (10.0, Color(0xFF2DB39E)),
    (18.0, Color(0xFFE3B324)),
    (26.0, Color(0xFFF08A24)),
    (34.0, Color(0xFFDB3B2F)),
  ];
  if (celsius <= stops.first.$1) return stops.first.$2;
  for (var i = 1; i < stops.length; i++) {
    final (from, color) = stops[i - 1];
    final (to, next) = stops[i];
    if (celsius <= to) {
      return Color.lerp(color, next, (celsius - from) / (to - from))!;
    }
  }
  return stops.last.$2;
}
