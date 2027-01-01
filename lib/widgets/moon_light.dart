import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'weather_shapes.dart';

/// The moon at [phase] (0 new, 0.5 full) as the sun lights it: soft where day
/// and night meet on it. Without an [image] it is one plain colour.
void paintMoon(
  Canvas canvas,
  Offset center, {
  required double radius,
  required double phase,
  required Color dark,
  ui.Image? image,
  bool isSouthern = false,
  bool hasGlow = false,
}) {
  // A thin moon gives little light.
  final light = 0.5 - 0.5 * math.cos(2 * math.pi * phase);
  final disc = Rect.fromCircle(center: Offset.zero, radius: radius);
  canvas
    ..save()
    ..translate(center.dx, center.dy);
  // In the south everybody sees it upside down.
  if (isSouthern) canvas.rotate(math.pi);
  canvas.drawCircle(Offset.zero, radius - 0.5, Paint()..color = dark);
  if (hasGlow) {
    canvas.drawCircle(
      Offset.zero,
      radius * 3.6,
      Paint()
        ..blendMode = BlendMode.screen
        ..shader = ui.Gradient.radial(
          Offset.zero,
          radius * 3.6,
          [
            Color.fromRGBO(196, 212, 255, 0.1 + 0.3 * light),
            Color.fromRGBO(170, 192, 255, 0.03 + 0.09 * light),
            const Color.fromRGBO(160, 184, 255, 0),
          ],
          const [0.2, 0.5, 1],
        ),
    );
  }
  if (image == null) {
    canvas
      ..drawPath(
        WeatherShapes.moon(Offset.zero, radius, phase),
        Paint()..color = const Color(0xFFD9DCE0),
      )
      ..restore();
    return;
  }

  void draw(double brightness, double opacity) => canvas.drawImageRect(
    image,
    Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
    disc,
    Paint()
      ..filterQuality = FilterQuality.medium
      ..colorFilter = ColorFilter.matrix([
        for (final channel in const [0, 1, 2]) ...[
          for (var i = 0; i < 5; i++) i == channel ? brightness : 0.0,
        ],
        0, 0, 0, opacity, 0, //
      ]),
  );

  // The dark side gets a little light from the earth.
  draw(0.9, 0.1);

  final side = phase < 0.5 ? 1.0 : -1.0;
  final inner = math.cos(2 * math.pi * phase);
  const steps = 32;
  final lit = Path()
    ..addPolygon([
      // Far outside the disc, so only the inner side is soft.
      for (var i = 0; i <= steps; i++)
        Offset.fromDirection(
          (i / steps - 0.5) * math.pi,
          radius * 1.6,
        ).scale(side, 1),
      for (var i = steps; i >= 0; i--)
        Offset(
          side * inner * radius * math.sin(math.pi * i / steps),
          -radius * math.cos(math.pi * i / steps),
        ),
    ], true);
  canvas.saveLayer(disc, Paint());
  draw(1.12, 1);
  canvas
    ..saveLayer(disc, Paint()..blendMode = BlendMode.dstIn)
    ..drawPath(
      lit,
      Paint()..maskFilter = MaskFilter.blur(BlurStyle.normal, radius * 0.09),
    )
    ..restore()
    ..restore()
    ..restore();
}
