import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'falling_lanes.dart';
import 'falling_mesh.dart';
import 'living_background.dart';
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
    this.rainAndSnow,
    this.seconds,
    this.ahead = 0,
  });

  /// A [WMO weather code](https://open-meteo.com/en/docs).
  final int code;
  final bool isDay;
  final double size;
  final String? semanticLabel;

  /// The codes of a day with both, instead of [code]: then one turns into the other
  /// and back, below the same cloud.
  final (int, int)? rainAndSnow;

  /// Lets it move; see [LivingClock]. Without it the icon stands still.
  final ValueListenable<double>? seconds;

  /// How many seconds it is ahead of [seconds], so that icons next to each other
  /// do not move as one.
  final double ahead;

  @override
  Widget build(BuildContext context) => Semantics(
    label: semanticLabel,
    child: RepaintBoundary(
      child: CustomPaint(
        size: Size.square(size),
        painter: _GlyphPainter(
          code,
          rainAndSnow: rainAndSnow,
          seconds: seconds,
          ahead: ahead,
          isDay: isDay,
          colors: Theme.of(context).brightness == Brightness.dark
              ? _GlyphColors.dark
              : _GlyphColors.light,
        ),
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
    snow: Color(0xFF2E93C4),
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
  _GlyphPainter(
    this.code, {
    required this.isDay,
    required this.colors,
    this.rainAndSnow,
    this.seconds,
    required this.ahead,
  }) : super(repaint: seconds);

  final (int, int)? rainAndSnow;
  final ValueListenable<double>? seconds;
  final double ahead;

  final int code;
  final bool isDay;
  final _GlyphColors colors;

  /// The cloud is in the same place in every icon, so that the clouds of icons
  /// next to each other line up. The rest goes around it.
  static const _cloudBox = Rect.fromLTWH(3, 3.9, 18, 10.6);

  @override
  void paint(Canvas canvas, Size size) {
    // Drawn on a grid of 24 by 24.
    canvas.scale(size.width / 24, size.height / 24);
    if (rainAndSnow case (final first, final second)?) {
      _precipitation(canvas, first, second);
      return;
    }
    switch (code) {
      case 0:
        _light(canvas, const Offset(12, 12), 5.2);
      case 1 || 2:
        _light(canvas, const Offset(16.8, 6.7), 3.5);
        _cloud(canvas);
      case 45 || 48:
        _cloud(canvas);
        for (final (y, left, right, side) in const [
          (17.7, 4.0, 17.0, 1),
          (21.5, 7.0, 20.0, -1),
        ]) {
          canvas.drawLine(
            Offset(left + _sway * side, y),
            Offset(right + _sway * side, y),
            _stroke(colors.cloud, 2),
          );
        }
      case 56 || 57 || 66 || 67:
        // Freezing rain has something of both.
        _precipitation(canvas, 61, 71);
      case >= 51:
        _precipitation(canvas, code, null);
      default:
        canvas.drawPath(
          WeatherShapes.cloud(Rect.fromLTWH(10.2 - 0.6 * _sway, 0.9, 13, 8.2)),
          Paint()..color = colors.farCloud,
        );
        _cloud(canvas);
    }
  }

  double get _time => (seconds?.value ?? LivingClock.still) + ahead;

  /// From -1 to 1 and back.
  double get _sway => math.sin(_time * 2 * math.pi / 7.5);

  /// What falls from a cloud; see [FallingLanes].
  void _precipitation(Canvas canvas, int code, int? other) {
    final mesh = FallingMesh();
    for (final FallingParticle(:at, :radius, :length, :opacity, :isSnow)
        in FallingLanes.at(_time, code, other: other)) {
      if (isSnow) {
        mesh.flake(
          at,
          radius,
          colors.snow.withValues(alpha: opacity),
          sharpness: 0.6,
        );
      } else {
        mesh.bead(
          at,
          at + const Offset(FallingLanes.slant, -1) * length,
          radius,
          colors.rain.withValues(alpha: opacity),
        );
      }
    }
    // It comes from inside the cloud, and never shows above it.
    canvas.save();
    canvas.clipRect(const Rect.fromLTRB(0, 11.5, 24, 24));
    mesh.draw(canvas);
    canvas.restore();
    _cloud(canvas);
    if (math.max(code, other ?? 0) >= 95) {
      canvas.drawPath(
        WeatherShapes.bolt(FallingLanes.bolt),
        Paint()..color = colors.bolt,
      );
    }
  }

  /// The sun, or the moon at night: lit on the right, the side that shows from
  /// behind the cloud.
  void _light(Canvas canvas, Offset center, double radius) {
    if (!isDay) {
      final disc = Path()
        ..addOval(Rect.fromCircle(center: center, radius: radius * 1.35));
      final bite = Path()
        ..addOval(
          Rect.fromCircle(
            center: center + Offset(-radius * 0.75, -radius * 0.5),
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
      final ray = Offset.fromDirection(
        i * math.pi / 4 + (_time - LivingClock.still) * 0.25,
      );
      canvas.drawLine(
        center + ray * radius * 1.45,
        center + ray * radius * 1.9,
        _stroke(colors.sun, radius * 0.36),
      );
    }
  }

  void _cloud(Canvas canvas) {
    canvas.drawPath(
      WeatherShapes.cloud(_cloudBox),
      Paint()..color = colors.cloud,
    );
  }

  static Paint _stroke(Color color, double width) => Paint()
    ..color = color
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round
    ..style = PaintingStyle.stroke;

  @override
  bool shouldRepaint(_GlyphPainter old) =>
      old.code != code ||
      old.rainAndSnow != rainAndSnow ||
      old.seconds != seconds ||
      old.ahead != ahead ||
      old.isDay != isDay ||
      old.colors != colors;
}
