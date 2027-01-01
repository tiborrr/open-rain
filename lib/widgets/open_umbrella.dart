import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../utils/rain_intensity_scale.dart';
import '../utils/sky_scene.dart';
import 'falling_mesh.dart';
import 'living_background.dart';

/// An umbrella in use: it opens when it comes on the screen, and then the rain of
/// [scene] splashes on it, as on the website. The icon fonts only have a closed
/// one, and a parasol.
class OpenUmbrella extends StatelessWidget {
  const OpenUmbrella({super.key, required this.size, required this.scene});

  final double size;
  final SkyScene scene;

  @override
  Widget build(BuildContext context) => LivingClock(
    framesPerSecond: 60,
    builder: (context, seconds) => RepaintBoundary(
      child: CustomPaint(
        size: Size.square(size),
        painter: _OpenUmbrellaPainter(seconds, scene),
      ),
    ),
  );
}

class _OpenUmbrellaPainter extends CustomPainter {
  _OpenUmbrellaPainter(this.seconds, this.scene) : super(repaint: seconds);

  final ValueListenable<double> seconds;
  final SkyScene scene;

  // As the icons: on a field of 24 by 24.
  static const _canopy = Rect.fromLTRB(2, 3.2, 22, 22);

  static const _opensAt = 0.4;
  static const _opensFor = 0.55;

  /// A little too far at first, as a real one.
  static const _spring = Cubic(0.3, 1.7, 0.5, 1);

  @override
  void paint(Canvas canvas, Size size) {
    final time = seconds.value;
    canvas.scale(size.width / 24, size.height / 24);
    final open = _spring.transform(
      ((time - _opensAt) / _opensFor).clamp(0.0, 1.0),
    );
    final raining = time - _opensAt - _opensFor;
    if (raining > 0) _rain(canvas, raining);

    final line = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.7
      ..strokeCap = StrokeCap.round;
    canvas
      ..drawPath(
        Path()
          ..moveTo(12, 2.2)
          ..lineTo(12, 19.3)
          ..arcToPoint(
            const Offset(16.2, 19.3),
            radius: const Radius.circular(2.1),
            clockwise: false,
          ),
        line,
      )
      // Closed, the cloth hangs along the stick.
      ..translate(12, _canopy.top)
      ..scale(0.2 + 0.8 * open, 1.35 - 0.35 * open)
      ..translate(-12, -_canopy.top)
      ..drawPath(_cloth, Paint()..color = Colors.white);
  }

  static final Path _cloth = () {
    final bottom = _canopy.center.dy;
    final path = Path()
      ..moveTo(_canopy.left, bottom)
      ..arcTo(_canopy, math.pi, math.pi, false);
    // The lower edge hangs between the ribs.
    final width = _canopy.width / 3;
    for (var i = 0; i < 3; i++) {
      final right = _canopy.right - i * width;
      path.quadraticBezierTo(
        right - width / 2,
        bottom - 3.2,
        right - width,
        bottom,
      );
    }
    return path..close();
  }();

  /// Each drop falls onto the cloth, and jumps off it to both sides.
  void _rain(Canvas canvas, double time) {
    const falls = 0.16;
    const splashes = 0.3;
    final mesh = FallingMesh();
    final drops = switch (scene.intensity) {
      RainIntensity.light => 3,
      RainIntensity.moderate => 5,
      RainIntensity.heavy => 8,
    };
    for (var i = 0; i < drops; i++) {
      final own = math.Random(i + 1);
      final every = 0.65 + 0.5 * own.nextDouble();
      final turns = time / every + own.nextDouble();
      // Every time somewhere else.
      final random = math.Random(i * 7919 + turns.floor());
      final since = (turns - turns.floor()) * every;
      final across = 1.8 * landingPlace(i, turns.floor(), random) - 0.9;
      final landing = Offset(
        12 + across * _canopy.width / 2,
        _canopy.center.dy -
            _canopy.height / 2 * math.sqrt(1 - across * across) -
            0.4,
      );
      final way = Offset(scene.slant, 1);
      if (since < falls) {
        final part = since / falls;
        final head = landing - way * 11 * (1 - part);
        mesh.drop(
          head,
          head - way * 4.5,
          0.8,
          Colors.white.withValues(alpha: 0.8 * part),
        );
        continue;
      }
      final splash = since - falls;
      if (splash > splashes) continue;
      for (final side in const [-1, 1]) {
        final speed = Offset(
          side * (9 + 16 * random.nextDouble()) + 12 * across,
          -(22 + 20 * random.nextDouble()),
        );
        mesh.flake(
          landing + speed * splash + Offset(0, 110 * splash * splash),
          0.85,
          Colors.white.withValues(alpha: 0.95 * (1 - splash / splashes)),
          sharpness: 0.6,
        );
      }
    }
    mesh.draw(canvas);
  }

  @override
  bool shouldRepaint(_OpenUmbrellaPainter old) =>
      old.seconds != seconds || old.scene != scene;
}
