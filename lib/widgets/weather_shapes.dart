import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// The shapes the weather icons and the sky are drawn with, so they look alike.
abstract final class WeatherShapes {
  WeatherShapes._();

  /// A cloud that fills [box], flat at the bottom.
  static Path cloud(Rect box) {
    final w = box.width;
    final h = box.height;
    Path circle(double x, double y, double r) => Path()
      ..addOval(
        Rect.fromCircle(
          center: Offset(box.left + x * w, box.bottom - y * h),
          radius: r * h,
        ),
      );
    final base = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(box.left, box.bottom - 0.5 * h, box.right, box.bottom),
          Radius.circular(0.25 * h),
        ),
      );
    return [
      circle(0.3, 0.42, 0.33),
      circle(0.57, 0.58, 0.42),
      circle(0.8, 0.34, 0.31),
    ].fold(base, (a, b) => Path.combine(PathOperation.union, a, b));
  }

  /// The lit part of the moon at [phase] (0 new, 0.5 full).
  static Path moon(
    Offset center,
    double radius,
    double phase, {
    bool isSouthern = false,
  }) {
    final isWaxing = phase < 0.5;
    final side = isWaxing != isSouthern ? 1.0 : -1.0;
    final inner = math.cos(2 * math.pi * phase);
    Offset at(double angle, double width) =>
        center +
        Offset(
          side * width * radius * math.sin(angle),
          -radius * math.cos(angle),
        );
    const steps = 32;
    return Path()..addPolygon([
      for (var i = 0; i <= steps; i++) at(math.pi * i / steps, 1),
      for (var i = steps; i >= 0; i--) at(math.pi * i / steps, inner),
    ], true);
  }

  static Path bolt(Rect box) => Path()
    ..addPolygon([
      for (final (x, y) in const [
        (0.62, 0.0),
        (0.05, 0.58),
        (0.44, 0.58),
        (0.3, 1.0),
        (0.95, 0.38),
        (0.54, 0.38),
      ])
        Offset(box.left + x * box.width, box.top + y * box.height),
    ], true);

  static Path drop(Rect box) {
    final r = box.width / 2;
    final center = Offset(box.center.dx, box.bottom - r);
    return Path()
      ..moveTo(box.center.dx, box.top)
      ..cubicTo(
        box.center.dx + r * 0.35,
        box.top + (box.height - r) * 0.45,
        box.right,
        center.dy - r * 0.75,
        box.right,
        center.dy,
      )
      ..arcToPoint(Offset(box.left, center.dy), radius: Radius.circular(r))
      ..cubicTo(
        box.left,
        center.dy - r * 0.75,
        box.center.dx - r * 0.35,
        box.top + (box.height - r) * 0.45,
        box.center.dx,
        box.top,
      )
      ..close();
  }

  static void snowflake(
    Canvas canvas,
    Offset center,
    double radius,
    Paint paint,
  ) {
    for (var i = 0; i < 6; i++) {
      final angle = math.pi / 2 + i * math.pi / 3;
      final arm = Offset.fromDirection(angle);
      canvas.drawLine(center, center + arm * radius, paint);
      final fork = center + arm * radius * 0.58;
      for (final turn in const [-0.9, 0.9]) {
        canvas.drawLine(
          fork,
          fork + Offset.fromDirection(angle + turn, radius * 0.34),
          paint,
        );
      }
    }
  }
}
