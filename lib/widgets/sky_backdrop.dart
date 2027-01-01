import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/models/weather_models.dart';
import '../utils/rain_intensity_scale.dart';
import '../utils/sky_scene.dart';
import 'falling_mesh.dart';
import 'living_background.dart';
import 'moon_light.dart';
import 'sky_ground.dart';
import 'sky_images.dart';
import 'sun_light.dart';

/// Paints [scene] behind [child], and lets it live: clouds drift and rain falls
/// with the real wind. Rain splashes on the bottom, snow stays there, and when it
/// freezes there is ice. The sun, moon and clouds stay in the top right corner of
/// [artSize], or in the right half when that is wider, so keep text out of there.
class SkyBackdrop extends StatefulWidget {
  const SkyBackdrop({
    super.key,
    required this.scene,
    required this.artSize,
    required this.child,
  });

  final SkyScene scene;
  final Size artSize;
  final Widget child;

  @override
  State<SkyBackdrop> createState() => _SkyBackdropState();
}

class _SkyBackdropState extends State<SkyBackdrop> {
  @override
  void initState() {
    super.initState();
    if (SkyImages.loaded == null) unawaited(_loadImages());
  }

  /// Until then, or without them, there is a sky without clouds and moon.
  Future<void> _loadImages() async {
    try {
      await SkyImages.load();
    } catch (error) {
      debugPrint('SkyBackdrop: no images: $error');
      return;
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final scene = widget.scene;
    final images = SkyImages.loaded;
    return LivingBackground(
      // Only a colour: nothing in it can move.
      moves: scene.cover != null,
      // What falls is fast; clouds, stars and the sun are slow.
      framesPerSecond: scene.falling == null ? 30 : 60,
      painter: (seconds) => _SkyPainter(seconds, scene, widget.artSize, images),
      child: widget.child,
    );
  }
}

class _SkyPainter extends CustomPainter {
  _SkyPainter(this.seconds, this.scene, this.artSize, this.images)
    : super(repaint: seconds);

  final ValueListenable<double> seconds;
  final SkyScene scene;
  final Size artSize;

  final SkyImages? images;

  bool get _isNight => scene.light == SkyLight.night;

  @override
  void paint(Canvas canvas, Size size) {
    final page = Offset.zero & size;
    canvas.clipRect(page);
    canvas.drawRect(
      page,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: scene.colors,
        ).createShader(page),
    );
    final cover = scene.cover;
    if (cover == null) return;

    final time = seconds.value;
    // On a wide screen there is room for more sky.
    final width = math.max(artSize.width, size.width * 0.5);
    final art = Rect.fromLTWH(size.width - width, 0, width, artSize.height);
    if (cover == SkyCover.clear || cover == SkyCover.partly) {
      if (_isNight) {
        _stars(canvas, size, time);
        if (cover == SkyCover.clear) _shootingStar(canvas, size, time);
        if (images case final images?) _moon(canvas, art, images.moon);
      } else {
        _sun(canvas, art, time);
      }
    }
    final flash = scene.hasThunder ? _flashAt(time) : 0.0;
    if (flash > 0) {
      canvas.drawRect(
        page,
        Paint()
          ..shader =
              RadialGradient(
                colors: [
                  Color.fromRGBO(214, 222, 255, 0.55 * flash),
                  Color.fromRGBO(214, 222, 255, 0.06 * flash),
                ],
              ).createShader(
                Rect.fromCircle(center: art.center, radius: art.width),
              ),
      );
    }
    if (images case final images?) {
      _clouds(canvas, size, art, cover, images, time, flash);
    }
    if (flash > 0) _bolt(canvas, art, flash, (time / _flashEvery).floor());
    final falling = scene.falling;
    final isSnow = falling == PrecipitationType.snow;
    // Ice: some of both.
    final share = falling == PrecipitationType.ice ? 0.5 : 1.0;
    if (falling != null && !isSnow) {
      _rain(canvas, size, art, time, share: share);
    }
    if (isSnow || falling == PrecipitationType.ice) {
      _snow(canvas, size, art, time, share: share);
    }
    // The ground. Snow lies on top of ice, but a few flakes do not stay.
    if (isSnow && !scene.hasOnlyDrops) {
      paintLyingSnow(
        canvas,
        size,
        time,
        light: scene.light,
        intensity: scene.intensity,
      );
    } else if (scene.isFreezing) {
      if (images case final images?) _coldMist(canvas, size, images.fog, time);
      paintIceSheet(canvas, size, time);
    }
    if (falling != null && !isSnow) {
      paintSplashes(
        canvas,
        size,
        time,
        intensity: scene.intensity,
        hasOnlyDrops: scene.hasOnlyDrops,
        share: share,
        slant: scene.slant,
      );
    }
  }

  /// Where it really is: in the east in the morning, highest at noon. It comes up
  /// when the app opens.
  void _sun(Canvas canvas, Rect art, double time) {
    final progress = scene.sunProgress;
    final isLow = scene.light == SkyLight.twilight;
    final rise = Curves.easeOutCubic.transform((time / 1.6).clamp(0.0, 1.0));
    final center = Offset(
      art.left + art.width * (0.34 + 0.42 * progress),
      art.height *
          (0.66 - 0.26 * math.sin(math.pi * progress) + 0.22 * (1 - rise)),
    );
    paintSunLight(
      canvas,
      center,
      radius: art.height * (isLow ? 0.13 : 0.12),
      reach:
          art.height * (isLow ? 1.15 : 1) * (1 + 0.04 * math.sin(time * 0.8)),
      low: isLow ? 1 : 0,
    );
  }

  void _moon(Canvas canvas, Rect art, ui.Image image) => paintMoon(
    canvas,
    Offset(art.left + art.width * 0.62, art.height * 0.42),
    radius: art.height * 0.18,
    phase: scene.moonPhase,
    isSouthern: scene.isSouthern,
    image: image,
    // No stars in front of the dark side: that is only as dark as the sky.
    dark: Color.lerp(scene.colors.first, scene.colors.last, 0.25)!,
    hasGlow: true,
  );

  void _stars(Canvas canvas, Size size, double time) {
    // The same stars every time.
    final random = math.Random(7);
    final count = (size.width * size.height / 1500).round();
    for (var i = 0; i < count; i++) {
      final at = Offset(
        random.nextDouble() * size.width,
        random.nextDouble() * size.height,
      );
      final radius = 0.5 + random.nextDouble() * random.nextDouble();
      final twinkle = math.sin(time * (0.6 + random.nextDouble() * 1.6) + i);
      canvas.drawCircle(
        at,
        radius,
        Paint()..color = Colors.white.withValues(alpha: 0.42 + 0.26 * twinkle),
      );
    }
  }

  void _shootingStar(Canvas canvas, Size size, double time) {
    const every = 11.0;
    const lasts = 0.8;
    final since = time - 4;
    if (since < 0 || since % every > lasts) return;
    final part = since % every / lasts;
    final random = math.Random((since / every).floor());
    final head =
        Offset(
          size.width * (0.3 + 0.5 * random.nextDouble()),
          size.height * (0.05 + 0.2 * random.nextDouble()),
        ) +
        const Offset(-130, 52) * part;
    const tail = Offset(46, -18.4);
    canvas.drawLine(
      head,
      head + tail,
      Paint()
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round
        ..shader = ui.Gradient.linear(head, head + tail, [
          Colors.white.withValues(alpha: 0.9 * math.sin(math.pi * part)),
          Colors.white.withValues(alpha: 0),
        ]),
    );
  }

  /// The shade and the light of the clouds, single ones or a grey deck.
  (Color, Color) _cloudColors({required bool isDeck}) {
    final isWet = scene.falling != null && !scene.hasOnlyDrops;
    return switch (scene.light) {
      SkyLight.day when !isDeck => const (Color(0xFF7B92B0), Colors.white),
      SkyLight.day when isWet => const (Color(0xFF36465A), Color(0xFF9DACBC)),
      SkyLight.day => const (Color(0xFF465A70), Color(0xFFC6D2DE)),
      SkyLight.twilight when !isDeck => const (
        Color(0xFF6B5380),
        Color(0xFFFFDCC4),
      ),
      SkyLight.twilight when isWet => const (
        Color(0xFF3A3450),
        Color(0xFFA98994),
      ),
      SkyLight.twilight => const (Color(0xFF4A4060), Color(0xFFDDB0A8)),
      SkyLight.night when !isDeck => const (
        Color(0xFF1C2744),
        Color(0xFF8797B8),
      ),
      SkyLight.night when isWet => const (Color(0xFF121A28), Color(0xFF4B5A72)),
      SkyLight.night => const (Color(0xFF172133), Color(0xFF5D6D88)),
    };
  }

  /// Gives an image without colour its [shade] and [light].
  static ColorFilter _tint(Color shade, Color light, double opacity) =>
      ColorFilter.matrix([
        for (final (from, to) in [
          (shade.r, light.r),
          (shade.g, light.g),
          (shade.b, light.b),
        ]) ...[to - from, 0, 0, 0, from * 255],
        0, 0, 0, opacity, 0, //
      ]);

  void _clouds(
    Canvas canvas,
    Size size,
    Rect art,
    SkyCover cover,
    SkyImages images,
    double time,
    double flash,
  ) {
    // Pixels per second.
    final wind = 3 + math.min(scene.windAcross.abs(), 90) * 0.28;
    final drift = time * (scene.windAcross < 0 ? -wind : wind);
    switch (cover) {
      case SkyCover.clear:
        break;
      case SkyCover.partly:
        _singleClouds(canvas, art, images.clouds, drift);
      case SkyCover.overcast:
        final (shade, light) = _cloudColors(isDeck: true);
        Color lit(Color color) => Color.lerp(color, Colors.white, 0.4 * flash)!;
        // What is far away is hazy, and seems to move slowly.
        final haze = Color.lerp(scene.colors.first, scene.colors.last, 0.3)!;
        ColorFilter tint(double depth, [double opacity = 1]) => _tint(
          Color.lerp(shade, haze, 0.6 * depth)!,
          lit(Color.lerp(light, shade, 0.5 * depth)!),
          opacity,
        );
        final [back, middle, front] = images.decks;
        // All over the sky, but calm behind the text.
        _endless(canvas, size, [
          (back, art.height * 0.95, drift * 0.3 + 300, tint(1)),
          (middle, art.height * 0.9, drift * 0.6 + 120, tint(0.5)),
          (front, art.height * 0.92, drift, tint(0)),
          if (scene.falling != null && !scene.hasOnlyDrops)
            (images.scud, art.height, drift * 1.7 + 60, tint(0.35, 0.75)),
        ]);
      case SkyCover.fog:
        final (shade, light) = switch (scene.light) {
          SkyLight.day => const (Color(0xFF9FB0C0), Color(0xFFE6EDF2)),
          SkyLight.twilight => const (Color(0xFF9A8496), Color(0xFFE8CFCB)),
          SkyLight.night => const (Color(0xFF52627A), Color(0xFF94A4BA)),
        };
        _endless(canvas, size, [
          (images.fog, size.height * 0.85, time * 5, _tint(shade, light, 0.35)),
          (
            images.fog,
            size.height * 1.15,
            420 - time * 3.2,
            _tint(shade, light, 0.35),
          ),
        ]);
    }
  }

  /// Cold air that creeps over the ice.
  void _coldMist(Canvas canvas, Size size, ui.Image fog, double time) {
    const height = 62.0;
    final tint = _tint(const Color(0xFF9CC4E4), const Color(0xFFEAF6FF), 0.45);
    canvas
      ..save()
      ..translate(0, size.height - height + 6);
    _endless(canvas, size, [
      (fog, height, time * 4, tint),
      (fog, height * 0.8, 200 - time * 2.5, tint),
    ]);
    canvas.restore();
  }

  /// Images as wide as the sky that go on without an end: each with its height,
  /// how far it has moved, and its colours.
  void _endless(
    Canvas canvas,
    Size size,
    List<(ui.Image, double, double, ColorFilter)> layers,
  ) {
    final height = layers.map((layer) => layer.$2).reduce(math.max);
    final area = Offset.zero & Size(size.width, height);
    canvas.saveLayer(area, Paint());
    for (final (image, height, moved, colors) in layers) {
      const border = SkyImages.border;
      final part = Rect.fromLTRB(
        border,
        0,
        image.width - border,
        image.height.toDouble(),
      );
      final width = part.width * height / part.height;
      final paint = Paint()
        // Or a line shows where one ends and the next begins.
        ..isAntiAlias = false
        ..filterQuality = FilterQuality.medium
        ..colorFilter = colors;
      for (var x = moved % width - width; x < size.width; x += width) {
        canvas.drawImageRect(
          image,
          part,
          Rect.fromLTWH(x, 0, width, height),
          paint,
        );
      }
    }
    canvas
      ..drawRect(
        area,
        Paint()
          ..blendMode = BlendMode.dstIn
          ..shader = ui.Gradient.linear(
            Offset.zero,
            Offset(size.width, 0),
            const [Color(0x47000000), Color(0x66000000), Color(0xFF000000)],
            const [0, 0.35, 0.85],
          ),
      )
      ..restore();
  }

  /// Next to the text each cloud dissolves as a whole: one that is cut off does
  /// not look like a cloud.
  void _singleClouds(
    Canvas canvas,
    Rect art,
    List<ui.Image> clouds,
    double drift,
  ) {
    final (shade, light) = _cloudColors(isDeck: false);
    final left = art.left + 10;
    final way = art.right - left;
    final isWide = way > 380;
    // From the back to the front: the small ones are far away, so they are pale
    // and seem to move slowly. [start] is the place of the first one.
    for (final (layer, (count, start, top, size, speed, strength)) in [
      (isWide ? 4 : 2, 0.1, 0.24, 0.42, 0.35, 0.6),
      (isWide ? 2 : 1, 0.7, 0.3, 0.72, 0.65, 0.85),
      (isWide ? 2 : 1, 0.2, 0.5, 1.0, 1.0, 1.0),
    ].indexed) {
      for (var i = 0; i < count; i++) {
        // Those of one layer are always as far apart.
        final x = ((i + start) / count * way + drift * speed) % way;
        final opacity = Curves.easeInOut.transform((x / 55).clamp(0.0, 1.0));
        final image = clouds[(layer + i) % clouds.length];
        final width = math.min(art.width * 0.72, 200) * size;
        canvas.drawImageRect(
          image,
          Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
          Rect.fromLTWH(
            left + x,
            art.height * (top + (i.isOdd ? 0.1 : 0)),
            width,
            width * image.height / image.width,
          ),
          Paint()
            ..filterQuality = FilterQuality.medium
            ..colorFilter = _tint(shade, light, opacity * strength),
        );
      }
    }
  }

  /// White, bright below the clouds and faint behind the text.
  static Color _fallingColor(Offset at, Rect art, double opacity) {
    final center = Offset(art.center.dx, art.bottom * 0.85);
    final away = (at - center).distance / (art.width * 0.75);
    final faint = Curves.easeInOut.transform(
      ((away - 0.35) / 0.65).clamp(0.0, 1.0),
    );
    return Colors.white.withValues(alpha: opacity * (1 - 0.7 * faint));
  }

  /// How many flakes there are.
  double get _perArea => switch (scene.intensity) {
    _ when scene.hasOnlyDrops => 0.25,
    RainIntensity.light => 1.0,
    RainIntensity.moderate => 1.9,
    RainIntensity.heavy => 3.2,
  };

  /// How many drops there are, and how big they are: most rain is fine and calm,
  /// and only a downpour is full of long streaks.
  (double, double) get _rainStrength => switch (scene.intensity) {
    _ when scene.hasOnlyDrops => (0.28, 0.75),
    RainIntensity.light => (0.55, 0.75),
    RainIntensity.moderate => (1.0, 0.85),
    RainIntensity.heavy => (2.6, 1.1),
  };

  /// Far away the rain is a curtain of thin threads. Close by there are few drops,
  /// long and fast.
  void _rain(
    Canvas canvas,
    Size size,
    Rect art,
    double time, {
    double share = 1,
  }) {
    final random = math.Random(3);
    final (many, big) = _rainStrength;
    final base = size.width * size.height / 3400 * many * share;
    final mesh = FallingMesh();
    for (final (part, length, speed, width, opacity) in const [
      (2.6, 13.0, 260.0, 0.75, 0.38),
      (1.3, 24.0, 430.0, 1.1, 0.6),
      (0.4, 46.0, 700.0, 1.7, 0.62),
    ]) {
      for (var i = 0; i < base * part; i++) {
        // No two drops are alike.
        final own = big * (0.8 + 0.4 * random.nextDouble());
        final slant = scene.slant + 0.05 * (random.nextDouble() - 0.5);
        final way = size.height + length * own;
        final aside = size.height * slant.abs() + 10;
        final x = random.nextDouble() * (size.width + aside);
        final fallen = (random.nextDouble() * way + time * speed * own) % way;
        final head = Offset(
          x - (slant > 0 ? aside : 0) + fallen * slant,
          fallen,
        );
        mesh.drop(
          head,
          head - Offset(slant, 1) * length * own,
          width * big,
          _fallingColor(head, art, opacity * (0.6 + 0.4 * random.nextDouble())),
        );
      }
    }
    mesh.draw(canvas);
  }

  /// Snow takes its time and swings on its way. The flakes close by are out of
  /// focus.
  void _snow(
    Canvas canvas,
    Size size,
    Rect art,
    double time, {
    double share = 1,
  }) {
    final random = math.Random(5);
    final base = size.width * size.height / 3400 * _perArea * share;
    final mesh = FallingMesh();
    for (final (many, radius, speed, opacity, sharpness) in const [
      (3.0, 1.3, 15.0, 0.6, 0.3),
      (1.5, 2.3, 26.0, 0.85, 0.4),
      (0.45, 3.8, 42.0, 0.9, 0.45),
      (0.12, 9.0, 64.0, 0.28, 0.15),
    ]) {
      for (var i = 0; i < base * many; i++) {
        final own = 0.7 + 0.6 * random.nextDouble();
        final start = random.nextDouble();
        final way = size.height + 2 * radius * own;
        final fallen = (start * way + time * speed * own) % way;
        final swing =
            7 * math.sin(time * (0.5 + start) + i) +
            3 * math.sin(time * (1.3 + own) + 2.1 * i) +
            // Snow drifts further than rain, but not out of the picture.
            time * speed * scene.slant * 1.4;
        final span = size.width + 2 * radius;
        final at = Offset(
          (random.nextDouble() * span + swing) % span - radius,
          fallen - radius,
        );
        mesh.flake(
          at,
          radius * own,
          _fallingColor(at, art, opacity),
          sharpness: sharpness,
        );
      }
    }
    mesh.draw(canvas);
  }

  static const _flashEvery = 6.0;

  /// One soft flash at a time, far below what can harm anyone who is sensitive to
  /// flashes. Without motion there is always one.
  static double _flashAt(double time) {
    final since = time % _flashEvery;
    return since < 0.08 ? 1 : math.max(0, 1 - (since - 0.08) / 1.1);
  }

  void _bolt(Canvas canvas, Rect art, double flash, int seed) {
    final random = math.Random(seed);
    final top = Offset(
      art.left + art.width * (0.35 + 0.35 * random.nextDouble()),
      art.height * 0.5,
    );
    final path = Path()..moveTo(top.dx, top.dy);
    var at = top;
    const joints = 7;
    for (var i = 1; i <= joints; i++) {
      at = Offset(
        at.dx + (random.nextDouble() - 0.55) * 26,
        top.dy + i * art.height * 0.5 / joints,
      );
      path.lineTo(at.dx, at.dy);
      if (i == 3) {
        path
          ..relativeLineTo(15, 11)
          ..relativeLineTo(5, 14)
          ..moveTo(at.dx, at.dy);
      }
    }
    for (final (width, color) in [
      (9.0, const Color(0xFFB9C6FF).withValues(alpha: 0.25 * flash)),
      (4.0, const Color(0xFFDCE3FF).withValues(alpha: 0.5 * flash)),
      (1.8, Colors.white.withValues(alpha: flash)),
    ]) {
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round
          ..strokeWidth = width
          ..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(_SkyPainter old) =>
      old.seconds != seconds ||
      old.scene != scene ||
      old.artSize != artSize ||
      old.images != images;
}
