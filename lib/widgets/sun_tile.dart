import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/l10n.dart';
import '../utils/clock_format.dart';
import '../utils/sun_path.dart';
import 'moon_phases.dart';
import 'sun_light.dart';
import 'weather_tiles.dart';

/// The way of the sun through today, over a landscape in the light of now. When
/// it comes on the screen, the sun rises and goes to where it is. The phases of
/// the moon are on the ground: in the sky the summer sun needs the room.
class SunTile extends StatelessWidget {
  const SunTile({
    super.key,
    required this.path,
    required this.utcOffset,
    required this.nowUtc,
    this.isSouthern = false,
  });

  final SunPath path;
  final Duration utcOffset;
  final DateTime nowUtc;

  /// There the moon is lit from the other side.
  final bool isSouthern;

  static final _softWhite = Colors.white.withValues(alpha: 0.92);

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final text = Theme.of(context).textTheme;
    final format = ClockFormat.of(context);
    final now = nowUtc;
    // Large text puts the sunset below the sunrise, on higher land.
    final scale = MediaQuery.textScalerOf(context).scale(10) / 10;
    final isStacked = scale > 1.3;

    String length(Duration time) =>
        l10n.hoursAndMinutes(time.inHours, time.inMinutes % 60);

    Widget time(String label, DateTime utc, CrossAxisAlignment side) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: side,
      children: [
        Text(label, style: text.bodySmall?.copyWith(color: _softWhite)),
        Text(
          format.time(utc.add(utcOffset)),
          style: text.titleLarge?.copyWith(
            fontWeight: FontWeight.w700,
            color: Colors.white,
          ),
        ),
      ],
    );

    return TileSurface(
      background: (seconds) => SunScenePainter(
        seconds,
        path: path,
        now: now,
        ground:
            34 +
            44 * scale * (isStacked ? 2 : 1) +
            MoonPhases.heightOf(context),
      ),
      child: Column(
        // Next to a higher card the times stay on the ground.
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          TileLabel(
            icon: Symbols.wb_twilight_rounded,
            color: _softWhite,
            label: path.isUpAt(now)
                ? l10n.daylightLeft(length(path.sunset.difference(now)))
                : l10n.daylightTotal(length(path.daylight)),
          ),
          const SizedBox(height: 118),
          Column(
            children: [
              SizedBox(
                width: double.infinity,
                child: Flex(
                  direction: isStacked ? Axis.vertical : Axis.horizontal,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: isStacked ? MainAxisSize.min : MainAxisSize.max,
                  children: [
                    time(
                      l10n.sunriseLabel,
                      path.sunrise,
                      CrossAxisAlignment.start,
                    ),
                    time(
                      l10n.sunsetLabel,
                      path.sunset,
                      isStacked
                          ? CrossAxisAlignment.start
                          : CrossAxisAlignment.end,
                    ),
                  ],
                ),
              ),
              MoonPhases(
                nowUtc: now,
                utcOffset: utcOffset,
                isSouthern: isSouthern,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class SunScenePainter extends CustomPainter {
  SunScenePainter(
    this.seconds, {
    required this.path,
    required this.now,
    required this.ground,
  }) : super(repaint: seconds);

  final ValueListenable<double> seconds;
  final SunPath path;
  final DateTime now;

  /// How high the land is, with the times on it.
  final double ground;

  /// The sky from top to bottom by how long the sun is up (or, below 0, still to
  /// come up), in minutes. Dark enough for white text at the top.
  static const _skies = [
    (-75.0, [Color(0xFF0A1433), Color(0xFF16254F), Color(0xFF2A3F73)]),
    (-20.0, [Color(0xFF1B2A63), Color(0xFF553F7E), Color(0xFFB9606B)]),
    (12.0, [Color(0xFF2B3F86), Color(0xFF8A5486), Color(0xFFF08A54)]),
    (55.0, [Color(0xFF27589E), Color(0xFF6D8DBB), Color(0xFFF6C48A)]),
    (120.0, [Color(0xFF12539F), Color(0xFF3F85CB), Color(0xFFA9D3F2)]),
  ];

  static List<Color> skyColors(double minutesUp) {
    for (final (i, (until, colors)) in _skies.indexed) {
      if (minutesUp > until) continue;
      if (i == 0) return colors;
      final (from, before) = _skies[i - 1];
      final part = (minutesUp - from) / (until - from);
      return [
        for (final (j, color) in colors.indexed)
          Color.lerp(before[j], color, part)!,
      ];
    }
    return _skies.last.$2;
  }

  /// The land from far to near. The near one is dark enough for white text.
  static List<Color> landColors(List<Color> sky) => [
    for (final share in const [0.5, 0.7, 0.86])
      Color.lerp(sky.last, const Color(0xFF0B2A3A), share)!,
  ];

  double get _rise => path.positionOf(path.sunrise);
  // Not positionOf: at 24 hours of light that would be 0 again.
  double get _set => 1 - _rise;

  /// Where the sun is, from 0 to 1 by [SunPath.positionOf]. First it goes there,
  /// from sunrise or, before that, from midnight.
  double _sunAt(double time) {
    final at = path.positionOf(now);
    final from = at < _rise ? at : _rise;
    final part = Curves.easeInOutCubic.transform(
      ((time - 0.2) / 2.2).clamp(0.0, 1.0),
    );
    return from + (at - from) * part;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final page = Offset.zero & size;
    final time = seconds.value;
    final horizon = size.height - ground;
    final sunAt = _sunAt(time);
    final minutesUp = math.min(sunAt - _rise, _set - sunAt) * 1440;
    final sky = skyColors(minutesUp);
    canvas
      ..clipRect(page)
      ..drawRect(
        page,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset.zero,
            Offset(0, horizon),
            sky,
            const [0, 0.5, 1],
          ),
      );
    final dark = ((10 - minutesUp) / 70).clamp(0.0, 1.0);
    if (dark > 0) _stars(canvas, Size(size.width, horizon), time, dark);

    // The sun rises above its time on the left and sets above that on the right.
    final left = math.min(size.width * 0.13, 70.0);
    final width = size.width - 2 * left;
    // A long day is a high one.
    final share = (path.daylight.inMinutes / 1440).clamp(0.3, 0.7);
    final high = (horizon - 50) * (0.5 + 0.5 * (share - 0.3) / 0.4);
    Offset at(double position) => Offset(
      left + (position - _rise) / (_set - _rise) * width,
      horizon - path.heightAt(position) * high,
    );

    _arc(canvas, at, sunAt, 1 - 0.65 * dark);
    _sun(canvas, at(sunAt), minutesUp, time);
    _land(canvas, size, horizon, sky, at(sunAt));
  }

  /// Dots for the way to go, and a line for the way the sun has gone.
  void _arc(
    Canvas canvas,
    Offset Function(double) at,
    double sunAt,
    double light,
  ) {
    // It starts and ends behind the hills.
    const behind = 0.02;
    final start = _rise - behind;
    final end = _set + behind;
    const dots = 36;
    for (var i = 0; i <= dots; i++) {
      final position = start + (end - start) * i / dots;
      if (position < sunAt) continue;
      canvas.drawCircle(
        at(position),
        1.3,
        Paint()..color = Colors.white.withValues(alpha: 0.6),
      );
    }
    if (sunAt <= _rise) return;
    final until = math.min(sunAt, end);
    const steps = 60;
    final points = [
      for (var i = 0; i <= steps; i++) at(start + (until - start) * i / steps),
    ];
    canvas.drawPath(
      Path()..addPolygon(points, false),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..shader = ui.Gradient.linear(
          points.first,
          // A gradient needs some length, also right after sunrise.
          points.last + const Offset(1, 0),
          [
            const Color(0xFFFFB066).withValues(alpha: 0.35 * light),
            const Color(0xFFFFE9A8).withValues(alpha: light),
          ],
        ),
    );
  }

  void _sun(Canvas canvas, Offset center, double minutesUp, double time) {
    // Deep below the horizon it gives no light.
    final light = ((minutesUp + 80) / 80).clamp(0.0, 1.0);
    if (light == 0) return;
    final high = (minutesUp / 90).clamp(0.0, 1.0);
    paintSunLight(
      canvas,
      center,
      radius: 10 + 2 * (1 - high),
      // Low light spreads wide.
      reach: (130 - 40 * high) * (1 + 0.04 * math.sin(time * 1.1)),
      low: 1 - high,
      light: light,
    );
  }

  void _stars(Canvas canvas, Size size, double time, double opacity) {
    final random = math.Random(9);
    for (var i = 0; i < size.width * size.height / 900; i++) {
      final at = Offset(
        random.nextDouble() * size.width,
        random.nextDouble() * size.height,
      );
      final twinkle = math.sin(time * (0.6 + random.nextDouble() * 1.6) + i);
      canvas.drawCircle(
        at,
        0.5 + 0.7 * random.nextDouble(),
        Paint()
          ..color = Colors.white.withValues(
            alpha: opacity * (0.45 + 0.25 * twinkle),
          ),
      );
    }
  }

  /// Hills, with the light of the [sun] on the far ones.
  void _land(
    Canvas canvas,
    Size size,
    double horizon,
    List<Color> sky,
    Offset? sun,
  ) {
    final colors = landColors(sky);
    for (final (i, (down, height, length, shift)) in const [
      (0.0, 9.0, 150.0, 0.6),
      (11.0, 8.0, 105.0, 2.9),
      (25.0, 6.0, 190.0, 4.4),
    ].indexed) {
      final top = horizon + down;
      final hill = Path()..moveTo(0, size.height);
      for (var x = 0.0; x <= size.width + 4; x += 4) {
        final wave =
            math.sin(x / length * 2 + shift) +
            0.45 * math.sin(x / length * 4.7 + shift * 2);
        hill.lineTo(x, top - height * wave * 0.7);
      }
      hill
        ..lineTo(size.width, size.height)
        ..close();
      canvas.drawPath(
        hill,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(0, top - height),
            Offset(0, top + 34),
            [Color.lerp(colors[i], sky.last, 0.16 - 0.07 * i)!, colors[i]],
          ),
      );
    }
  }

  @override
  bool shouldRepaint(SunScenePainter old) =>
      old.seconds != seconds ||
      old.path.sunrise != path.sunrise ||
      old.path.sunset != path.sunset ||
      old.now != now ||
      old.ground != ground;
}
