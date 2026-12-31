import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

/// The sun as a camera sees it: too bright to have an edge or a colour of its
/// own, it only colours the air around it. High up it is nearly white; [low] (0 to 1) it
/// is a warm disc in a wide glow.
void paintSunLight(
  Canvas canvas,
  Offset center, {
  required double radius,
  required double reach,
  double low = 0,
  double light = 1,
}) {
  final near = Color.lerp(
    const Color(0xFFFFD98A),
    const Color(0xFFFFB873),
    low,
  )!;
  final far = Color.lerp(
    const Color(0xFFFFE3B0),
    const Color(0xFFFF7E4A),
    low,
  )!;
  final core = Color.lerp(
    const Color(0xFFFFFDF4),
    const Color(0xFFFFF1D2),
    low,
  )!;

  void glow(double size, List<(double, Color, double)> stops) =>
      canvas.drawCircle(
        center,
        size,
        Paint()
          // Light adds up, it does not cover.
          ..blendMode = BlendMode.screen
          ..shader = ui.Gradient.radial(
            center,
            size,
            [
              for (final (_, color, alpha) in stops)
                color.withValues(alpha: alpha * light),
            ],
            [for (final (at, _, _) in stops) at],
          ),
      );

  // The air, then the haze close to the sun, then the sun itself. Each fades
  // like light does: fast at first and then for a long way.
  glow(reach, [
    (0, far, 0.5),
    (0.18, far, 0.3),
    (0.42, far, 0.11),
    (0.7, far, 0.03),
    (1, far, 0),
  ]);
  glow(radius * 4, [
    (0, near, 1),
    (0.2, near, 0.78),
    (0.36, near, 0.4),
    (0.6, near, 0.12),
    (1, near, 0),
  ]);
  glow(radius * 1.6, [
    (0, core, 1),
    (0.38, core, 1),
    (0.56, core, 0.7),
    (0.76, core, 0.22),
    (1, core, 0),
  ]);
}
