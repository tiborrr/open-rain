import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/models/weather_models.dart';

/// Wind that blows over the whole canvas: the way it really goes, as fast as it
/// blows, and with a gust every few seconds.
class WindPainter extends CustomPainter {
  WindPainter(
    this.seconds, {
    required this.from,
    required this.speed,
    this.gust,
    required this.isDark,
  }) : super(repaint: seconds);

  final ValueListenable<double> seconds;
  final WindDirection from;

  /// In km/h.
  final double speed;
  final double? gust;
  final bool isDark;

  static const _gustEvery = 5.0;

  /// The sky, from where the wind comes from to where it goes. The streaks are
  /// lighter than it in the light theme too, so text stays readable on them.
  static List<Color> skyColors({required bool isDark}) => isDark
      ? const [Color(0xFF1A3E60), Color(0xFF172533)]
      : const [Color(0xFF9FC6EC), Color(0xFFCFE3F6)];

  static Color streakColor({required bool isDark}) => isDark
      ? const Color(0xFF8CC4F5).withValues(alpha: 0.32)
      : Colors.white.withValues(alpha: 0.95);

  /// In pixels per second. Light wind drifts, a storm races.
  static double _pace(double kmh) => 16 + math.min(kmh, 120) * 1.5;

  /// How far the wind has blown. Mostly at the average speed, and for a moment at
  /// that of the gusts.
  double _distanceAt(double time) {
    // How much of a gust is over after [x] of it (0 to pi): the sum of sin^4.
    double over(double x) =>
        3 * x / 8 - math.sin(2 * x) / 4 + math.sin(4 * x) / 32;
    final gusts = time / _gustEvery;
    final inGust = math.min(gusts % 1 * 2 * math.pi, math.pi);
    final gusting =
        (gusts.floor() * over(math.pi) + over(inGust)) *
        _gustEvery /
        (2 * math.pi);
    final average = _pace(speed);
    final extra = math.max(0.0, _pace(gust ?? 0) - average);
    return average * time + extra * gusting;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final reach = size.bottomRight(Offset.zero).distance / 2;
    final page = Rect.fromCircle(center: Offset.zero, radius: reach);
    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..translate(size.width / 2, size.height / 2)
      // From here on the wind blows to the right.
      ..rotate(from.index * math.pi / 4 + math.pi / 2)
      ..drawRect(
        page,
        Paint()
          ..shader = LinearGradient(
            colors: skyColors(isDark: isDark),
          ).createShader(page),
      );
    if (speed >= 0.5) _blow(canvas, reach);
    canvas.restore();
  }

  void _blow(Canvas canvas, double reach) {
    // A storm (75 km/h) fills the sky.
    final strength = (speed / 75).clamp(0.0, 1.0);
    final distance = _distanceAt(seconds.value);
    final lanes = math.max(5, (2 * reach / (14 - 5 * strength)).round());
    // The same streaks every time.
    final random = math.Random(11);
    for (var i = 0; i < lanes; i++) {
      // Every lane has its own streak, so they never lump together.
      final across =
          ((i + 0.2 + 0.6 * random.nextDouble()) / lanes * 2 - 1) * reach;
      final start = random.nextDouble();
      // The near ones are bold and pass faster.
      final near = random.nextDouble();
      final length =
          (46 + 60 * strength) * (0.7 + 0.8 * near) + 30 * random.nextDouble();
      // Comes in on one side, and again when its tail is out on the other.
      final way = 2 * reach + length + 60 * random.nextDouble();
      final head =
          -reach + (start * way + distance * (0.55 + 0.45 * near)) % way;
      _streak(canvas, head, across, length, near);
    }
  }

  /// Thin and faint at its tail, bold and round at its [head]. It follows a wave
  /// that stands still, so it winds its way over the canvas.
  void _streak(
    Canvas canvas,
    double head,
    double across,
    double length,
    double near,
  ) {
    const steps = 16;
    final width = 1.6 + 2.8 * near;
    Offset at(double part) {
      final x = head - length * (1 - part);
      return Offset(x, across + 4.5 * math.sin(x / 24 + across / 19));
    }

    final points = [for (var i = 0; i <= steps; i++) at(i / steps)];
    final body = Path()
      ..addPolygon([
        for (final (i, point) in points.indexed)
          point - Offset(0, width / 2 * i / steps),
        for (final (i, point) in points.indexed.toList().reversed)
          point + Offset(0, width / 2 * i / steps),
      ], true)
      ..addOval(Rect.fromCircle(center: points.last, radius: width / 2));
    final color = streakColor(isDark: isDark);
    canvas.drawPath(
      body,
      Paint()
        ..shader =
            LinearGradient(
              colors: [
                color.withValues(alpha: 0),
                color.withValues(alpha: color.a * (0.45 + 0.55 * near)),
              ],
            ).createShader(
              Rect.fromLTRB(head - length, across - 9, head, across + 9),
            ),
    );
  }

  @override
  bool shouldRepaint(WindPainter old) =>
      old.seconds != seconds ||
      old.from != from ||
      old.speed != speed ||
      old.gust != gust ||
      old.isDark != isDark;
}
