import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'weather_shapes.dart';

/// The icon of a weather code, in colour: a yellow sun, a grey cloud, blue
/// drops. Unlike a one-colour icon it tells the parts apart at a glance.
class WeatherGlyph extends StatelessWidget {
  const WeatherGlyph(
    this.code, {
    super.key,
    this.isDay = true,
    this.size = 28,
    this.semanticLabel,
  });

  /// A [WMO weather code](https://open-meteo.com/en/docs).
  final int code;
  final bool isDay;
  final double size;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) => Semantics(
    label: semanticLabel,
    child: CustomPaint(
      size: Size.square(size),
      painter: _GlyphPainter(
        code,
        isDay: isDay,
        colors: Theme.of(context).brightness == Brightness.dark
            ? _GlyphColors.dark
            : _GlyphColors.light,
      ),
    ),
  );
}

class _GlyphColors {
  const _GlyphColors({
    required this.sun,
    required this.moon,
    required this.cloud,
    required this.farCloud,
    required this.rain,
    required this.snow,
    required this.bolt,
  });

  static const light = _GlyphColors(
    sun: Color(0xFFF09A00),
    moon: Color(0xFF6A78B8),
    cloud: Color(0xFF8598AD),
    farCloud: Color(0xFFB4C1CF),
    rain: Color(0xFF1F6FE0),
    snow: Color(0xFF0088B0),
    bolt: Color(0xFFE88A00),
  );
  static const dark = _GlyphColors(
    sun: Color(0xFFFFC23D),
    moon: Color(0xFFCFD6FF),
    cloud: Color(0xFFBECAD6),
    farCloud: Color(0xFF74838F),
    rain: Color(0xFF6FAEFF),
    snow: Color(0xFF8FE0FA),
    bolt: Color(0xFFFFC23D),
  );

  final Color sun;
  final Color moon;
  final Color cloud;
  final Color farCloud;
  final Color rain;
  final Color snow;
  final Color bolt;
}

class _GlyphPainter extends CustomPainter {
  const _GlyphPainter(this.code, {required this.isDay, required this.colors});

  final int code;
  final bool isDay;
  final _GlyphColors colors;

  @override
  void paint(Canvas canvas, Size size) {
    // Drawn on a grid of 24 by 24.
    canvas.scale(size.width / 24, size.height / 24);
    switch (code) {
      case 0:
        _light(canvas, const Offset(12, 12), 5.2);
      case 1 || 2:
        _light(canvas, const Offset(15.5, 8.5), 4.2);
        _cloud(canvas, const Rect.fromLTWH(1.5, 10, 17, 10.5));
      case 45 || 48:
        _cloud(canvas, const Rect.fromLTWH(3.5, 2.5, 17, 10.5));
        for (final (y, left, right) in const [
          (16.5, 3.0, 17.0),
          (20.5, 7.0, 21.0),
        ]) {
          canvas.drawLine(
            Offset(left, y),
            Offset(right, y),
            _stroke(colors.cloud, 2),
          );
        }
      case 51 || 53 || 61 || 80:
        _showers(canvas);
        _rain(canvas, const [9, 15]);
      case 55 || 63 || 81:
        _showers(canvas);
        _rain(canvas, const [7, 12, 17]);
      case 65 || 82:
        _showers(canvas);
        _rain(canvas, const [5.5, 10, 14.5, 19], length: 6, width: 2.1);
      case 56 || 57 || 66 || 67:
        _showers(canvas);
        _rain(canvas, const [7.5]);
        _snow(canvas, const Offset(15.5, 18.7), 4);
      case 71 || 73 || 77 || 85:
        _showers(canvas);
        _snow(canvas, const Offset(12, 18.6), 4.6);
      case 75 || 86:
        _showers(canvas);
        _snow(canvas, const Offset(6.8, 18.7), 4.1);
        _snow(canvas, const Offset(17.2, 18.7), 4.1);
      case 95 || 96 || 99:
        _showers(canvas);
        _rain(canvas, const [6, 19]);
        canvas.drawPath(
          WeatherShapes.bolt(const Rect.fromLTWH(8.6, 12.4, 7, 11)),
          Paint()..color = colors.bolt,
        );
      default:
        canvas.drawPath(
          WeatherShapes.cloud(const Rect.fromLTWH(9, 4, 13.5, 8.5)),
          Paint()..color = colors.farCloud,
        );
        _cloud(canvas, const Rect.fromLTWH(1.5, 8, 18, 11.5));
    }
  }

  /// The sun, or the moon at night.
  void _light(Canvas canvas, Offset center, double radius) {
    if (!isDay) {
      final disc = Path()
        ..addOval(Rect.fromCircle(center: center, radius: radius * 1.35));
      final bite = Path()
        ..addOval(
          Rect.fromCircle(
            center: center + Offset(radius * 0.75, -radius * 0.5),
            radius: radius * 1.15,
          ),
        );
      canvas.drawPath(
        Path.combine(PathOperation.difference, disc, bite),
        Paint()..color = colors.moon,
      );
      return;
    }
    canvas.drawCircle(center, radius, Paint()..color = colors.sun);
    for (var i = 0; i < 8; i++) {
      final ray = Offset.fromDirection(i * math.pi / 4);
      canvas.drawLine(
        center + ray * radius * 1.45,
        center + ray * radius * 1.9,
        _stroke(colors.sun, radius * 0.36),
      );
    }
  }

  void _cloud(Canvas canvas, Rect box) {
    canvas.drawPath(WeatherShapes.cloud(box), Paint()..color = colors.cloud);
  }

  /// The cloud that something falls from.
  void _showers(Canvas canvas) =>
      _cloud(canvas, const Rect.fromLTWH(3, 1.8, 18, 11));

  void _rain(
    Canvas canvas,
    List<double> xs, {
    double length = 4.8,
    double width = 1.9,
  }) {
    for (final (i, x) in xs.indexed) {
      final top = Offset(x + 0.8, i.isEven ? 15.6 : 17);
      canvas.drawLine(
        top,
        top + Offset(-length * 0.35, length),
        _stroke(colors.rain, width),
      );
    }
  }

  void _snow(Canvas canvas, Offset center, double radius) =>
      WeatherShapes.snowflake(
        canvas,
        center,
        radius,
        _stroke(colors.snow, 1.25),
      );

  static Paint _stroke(Color color, double width) => Paint()
    ..color = color
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round
    ..style = PaintingStyle.stroke;

  @override
  bool shouldRepaint(_GlyphPainter old) =>
      old.code != code || old.isDay != isDay || old.colors != colors;
}
