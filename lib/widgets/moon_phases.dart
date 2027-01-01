import 'dart:async';
import 'dart:ui' as ui;

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/l10n.dart';
import '../utils/moon_phase.dart';
import '../utils/weather_utils.dart';
import 'moon_light.dart';
import 'sky_images.dart';

/// The moon of today and the dates of the next new, half and full one, in white
/// for on a dark ground.
class MoonPhases extends StatefulWidget {
  const MoonPhases({
    super.key,
    required this.nowUtc,
    required this.utcOffset,
    this.isSouthern = false,
  });

  final DateTime nowUtc;
  final Duration utcOffset;
  final bool isSouthern;

  static const _moonSize = 28.0;
  static const _lineHeight = 18.0;
  static const _rowGap = 12.0;

  static double _scaleOf(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(10) / 10;

  /// Large text needs two rows.
  static bool _isStacked(BuildContext context) => _scaleOf(context) > 1.3;

  /// Known before the layout: the land behind it must be as high.
  static double heightOf(BuildContext context) {
    final row = _moonSize + 6 + 2 * _lineHeight * _scaleOf(context);
    return 25 + (_isStacked(context) ? 2 * row + _rowGap : row);
  }

  @override
  State<MoonPhases> createState() => _MoonPhasesState();
}

class _MoonPhasesState extends State<MoonPhases> {
  @override
  void initState() {
    super.initState();
    if (SkyImages.loaded == null) unawaited(_loadImages());
  }

  /// Until then, or without them, the moon is plain.
  Future<void> _loadImages() async {
    try {
      await SkyImages.load();
    } catch (error) {
      debugPrint('MoonPhases: no images: $error');
      return;
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final text = Theme.of(context).textTheme.bodySmall;
    final phase = moonPhaseAt(widget.nowUtc);
    final date = DateFormat.MMMd(l10n.localeName);
    final moons = [
      (
        phase,
        l10n.today,
        WeatherUtils.formatPercent(l10n, (moonLitShare(phase) * 100).round()),
      ),
      for (final moon in comingMoons(widget.nowUtc, widget.utcOffset))
        (
          moon.phase,
          switch (moon.moment) {
            MoonMoment.newMoon => l10n.moonNew,
            MoonMoment.half => l10n.moonHalf,
            MoonMoment.full => l10n.moonFull,
          },
          date.format(moon.localDate),
        ),
    ];

    Widget line(String value, TextStyle? style) => SizedBox(
      height: MoonPhases._lineHeight * MoonPhases._scaleOf(context),
      // A long word on a narrow phone.
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(value, maxLines: 1, style: style),
      ),
    );

    Widget column((double, String, String) moon) => Expanded(
      child: Column(
        children: [
          CustomPaint(
            size: const Size.square(MoonPhases._moonSize),
            painter: _MoonPainter(
              phase: moon.$1,
              isSouthern: widget.isSouthern,
              image: SkyImages.loaded?.moon,
            ),
          ),
          const SizedBox(height: 6),
          line(
            moon.$2,
            text?.copyWith(color: Colors.white.withValues(alpha: 0.92)),
          ),
          line(
            moon.$3,
            text?.copyWith(color: Colors.white, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );

    final columns = MoonPhases._isStacked(context) ? 2 : 4;
    return Semantics(
      // Seen, the pictures say that this is about the moon.
      label: l10n.moonPhases(
        [for (final (_, name, value) in moons) '$name $value'].join(', '),
      ),
      excludeSemantics: true,
      child: SizedBox(
        height: MoonPhases.heightOf(context),
        child: Column(
          children: [
            Divider(height: 25, color: Colors.white.withValues(alpha: 0.16)),
            for (var i = 0; i < moons.length; i += columns) ...[
              if (i > 0) const SizedBox(height: MoonPhases._rowGap),
              Row(
                spacing: 4,
                children: [
                  for (final m in moons.skip(i).take(columns)) column(m),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _MoonPainter extends CustomPainter {
  const _MoonPainter({
    required this.phase,
    required this.isSouthern,
    required this.image,
  });

  final double phase;
  final bool isSouthern;
  final ui.Image? image;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2;
    paintMoon(
      canvas,
      center,
      radius: radius,
      phase: phase,
      dark: const Color(0x8C06121A),
      image: image,
      isSouthern: isSouthern,
    );
    // Else a new moon is hard to see on the ground.
    canvas.drawCircle(
      center,
      radius - 0.5,
      Paint()
        ..style = PaintingStyle.stroke
        ..color = Colors.white.withValues(alpha: 0.3),
    );
  }

  @override
  bool shouldRepaint(_MoonPainter old) =>
      old.phase != phase || old.isSouthern != isSouthern || old.image != image;
}
