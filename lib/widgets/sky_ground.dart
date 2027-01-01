import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../utils/rain_intensity_scale.dart';
import '../utils/sky_scene.dart';
import 'falling_mesh.dart';

/// How high the snow lies in the end, for each amount that falls.
double _snowDepth(RainIntensity intensity) => switch (intensity) {
  RainIntensity.light => 12,
  RainIntensity.moderate => 15,
  RainIntensity.heavy => 18,
};

/// Drops that land on the bottom of the picture: each leaves a ring in the water,
/// and a few droplets jump up, higher the harder it rains.
void paintSplashes(
  Canvas canvas,
  Size size,
  double time, {
  required RainIntensity intensity,
  required bool hasOnlyDrops,
  required double share,
  required double slant,
}) {
  // How many there are for each pixel, how big they are and how bright.
  final (amount, big, bright) = switch (intensity) {
    _ when hasOnlyDrops => (0.018, 0.6, 0.6),
    RainIntensity.light => (0.03, 0.65, 0.6),
    RainIntensity.moderate => (0.055, 0.75, 0.7),
    RainIntensity.heavy => (0.15, 1.05, 0.95),
  };
  final mesh = FallingMesh();
  final rings = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 0.9;
  final places = (size.width * amount * share).round();
  for (var i = 0; i < places; i++) {
    final own = math.Random(i);
    final every = 0.8 + 0.7 * own.nextDouble();
    final turns = time / every + own.nextDouble();
    // Every time somewhere else.
    final random = math.Random(i * 7919 + turns.floor());
    final since = (turns - turns.floor()) * every;
    const lasts = 0.5;
    if (since > lasts) continue;
    final part = since / lasts;
    // Some land a little further away: higher in the picture, and smaller.
    final near = random.nextDouble();
    final at = Offset(
      landingPlace(i, turns.floor(), random) * size.width,
      size.height - 2 - 7 * (1 - near),
    );
    final scale = big * (0.65 + 0.45 * near);
    final ring = 9 * scale * Curves.easeOut.transform(part);
    canvas.drawOval(
      Rect.fromCenter(center: at, width: 2 * ring, height: 0.55 * ring),
      rings..color = Colors.white.withValues(alpha: 0.5 * bright * (1 - part)),
    );
    final droplets = 3 + random.nextInt(3);
    for (var j = 0; j < droplets; j++) {
      final up = (50 + 35 * random.nextDouble()) * scale;
      final aside =
          ((j + random.nextDouble()) / droplets - 0.5) * 60 * scale +
          slant * 20;
      const gravity = 300.0;
      final height = up * since - gravity * since * since / 2;
      if (height < 0) continue;
      mesh.flake(
        at + Offset(aside * since, -height),
        (0.9 + 0.6 * random.nextDouble()) * scale,
        Colors.white.withValues(alpha: 0.85 * bright * (1 - 0.5 * part)),
        sharpness: 0.5,
      );
    }
  }
  mesh.draw(canvas);
}

/// Snow that stays on the bottom of the picture. There is some at the start, and
/// more in the first minute.
void paintLyingSnow(
  Canvas canvas,
  Size size,
  double time, {
  required SkyLight light,
  required RainIntensity intensity,
}) {
  final grown = Curves.easeOut.transform((time / 50).clamp(0.0, 1.0));
  final depth = _snowDepth(intensity) * (0.4 + 0.6 * grown);
  final (top, bottom) = switch (light) {
    SkyLight.day => const (Color(0xFFFFFFFF), Color(0xFFCBDAE8)),
    SkyLight.twilight => const (Color(0xFFFFEDE8), Color(0xFFBFA9BE)),
    SkyLight.night => const (Color(0xFFD3DEEE), Color(0xFF7F92B0)),
  };
  // A low bank in front of a higher one that is in the shade.
  for (final (height, phase, colors) in [
    (1.0, 2.0, [Color.lerp(top, bottom, 0.55)!, bottom]),
    (0.72, 0.0, [top, Color.lerp(top, bottom, 0.7)!]),
  ]) {
    final path = Path()..moveTo(0, size.height);
    for (var x = 0.0; x < size.width + 4; x += 4) {
      final wave =
          0.5 * math.sin(x / 47 + phase) +
          0.3 * math.sin(x / 23 + 2.3 * phase + 1) +
          0.2 * math.sin(x / 91 + 4 * phase);
      path.lineTo(x, size.height - depth * height * (0.68 + 0.32 * wave));
    }
    path
      ..lineTo(size.width + 4, size.height)
      ..close();
    canvas.drawPath(
      path,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, size.height - depth * height),
          Offset(0, size.height),
          colors,
        ),
    );
  }
}

const _ice = Color(0xFFDDF1FF);

/// A frozen puddle on the bottom of the picture, that glitters now and then.
void paintIceSheet(Canvas canvas, Size size, double time) {
  const depth = 11.0;
  double topAt(double x) =>
      size.height -
      depth +
      1.1 * math.sin(x / 61 + 1) +
      0.7 * math.sin(x / 27 + 2.5);
  final surface = Path()..moveTo(-2, topAt(-2));
  for (var x = 4.0; x < size.width + 8; x += 6) {
    surface.lineTo(x, topAt(x));
  }
  final sheet = Path.from(surface)
    ..lineTo(size.width + 8, size.height)
    ..lineTo(-2, size.height)
    ..close();
  canvas
    ..save()
    ..clipPath(sheet)
    ..drawPaint(
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, size.height - depth),
          Offset(0, size.height),
          [_ice.withValues(alpha: 0.62), const Color(0x8C86B4D8)],
        ),
    );
  // What is above it is reflected in slanting bands, and it has a few cracks.
  final random = math.Random(9);
  for (var x = -10.0; x < size.width; x += 22 + 40 * random.nextDouble()) {
    final width = 4 + 14 * random.nextDouble();
    canvas.drawPath(
      Path()..addPolygon([
        Offset(x + 12, size.height - depth - 2),
        Offset(x + 12 + width, size.height - depth - 2),
        Offset(x + width, size.height),
        Offset(x, size.height),
      ], true),
      Paint()
        ..color = Colors.white.withValues(
          alpha: 0.1 + 0.18 * random.nextDouble(),
        ),
    );
  }
  canvas
    ..restore()
    ..drawPath(
      surface,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1
        ..color = Colors.white.withValues(alpha: 0.85),
    );
  final glints = (size.width / 45).round();
  for (var i = 0; i < glints; i++) {
    final own = math.Random(i + 40);
    final x = (i + own.nextDouble()) / glints * size.width;
    final shine = math.sin(
      time * (0.5 + 0.5 * own.nextDouble()) + 7 * own.nextDouble(),
    );
    if (shine < 0.4) continue;
    _glint(canvas, Offset(x, topAt(x) + 1), 5.5 * (shine - 0.4) / 0.6);
  }
}

/// A star with four points.
void _glint(Canvas canvas, Offset at, double radius) {
  final path = Path()..moveTo(at.dx, at.dy - radius);
  for (final tip in [
    Offset(radius, 0),
    Offset(0, radius),
    Offset(-radius, 0),
    Offset(0, -radius),
  ]) {
    path.quadraticBezierTo(at.dx, at.dy, at.dx + tip.dx, at.dy + tip.dy);
  }
  canvas.drawPath(path, Paint()..color = Colors.white.withValues(alpha: 0.95));
}
