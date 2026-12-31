import 'dart:math' as math;

import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/models/weather_models.dart';
import '../l10n/l10n.dart';
import '../theme.dart';
import '../utils/radar_palette.dart';
import '../utils/weather_units.dart';
import '../utils/weather_utils.dart';
import 'living_background.dart';
import 'weather_shapes.dart';
import 'wind_painter.dart';

/// Tiles two by two, in one row when there is room, or below each other when large
/// text needs the width. A tile that is left over gets the full width.
class WeatherTileGrid extends StatelessWidget {
  const WeatherTileGrid(this.tiles, {super.key, this.gap = 12});

  final List<Widget> tiles;
  final double gap;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final scale = MediaQuery.textScalerOf(context).scale(1);
      final columns = switch (constraints.maxWidth / scale) {
        >= 620 when tiles.length == 4 => 4,
        >= 280 => 2,
        _ => 1,
      };
      return Column(
        spacing: gap,
        children: [
          for (var i = 0; i < tiles.length; i += columns)
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: gap,
                children: [
                  for (final tile in tiles.skip(i).take(columns))
                    Expanded(child: tile),
                ],
              ),
            ),
        ],
      );
    },
  );
}

/// The surface of a tile: a card of its own, or [isInset] in another card.
class TileSurface extends StatelessWidget {
  const TileSurface({
    super.key,
    required this.child,
    this.isInset = false,
    this.background,
    this.moves = true,
    this.framesPerSecond = 30,
  });

  final Widget child;
  final bool isInset;

  /// Fills the whole tile; see [LivingBackground].
  final CustomPainter Function(ValueNotifier<double> seconds)? background;
  final bool moves;
  final int framesPerSecond;

  @override
  Widget build(BuildContext context) {
    final content = Container(
      width: double.infinity,
      padding: EdgeInsets.all(isInset ? 12 : 16),
      child: child,
    );
    return MergeSemantics(
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: isInset
            ? BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(12),
              )
            : AppTheme.card(context),
        child: switch (background) {
          final background? => LivingBackground(
            painter: background,
            moves: moves,
            framesPerSecond: framesPerSecond,
            child: content,
          ),
          null => content,
        },
      ),
    );
  }
}

/// The small icon and label at the top of a tile.
class TileLabel extends StatelessWidget {
  const TileLabel({
    super.key,
    required this.icon,
    required this.label,
    this.color,
  });

  final IconData icon;
  final String label;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = this.color ?? theme.colorScheme.onSurfaceVariant;
    return Row(
      children: [
        Icon(icon, size: 16, color: color),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(color: color),
          ),
        ),
      ],
    );
  }
}

/// A value with its label, a picture of it, and what else there is to say.
class _WeatherTile extends StatelessWidget {
  const _WeatherTile({
    required this.icon,
    required this.label,
    required this.value,
    this.unit,
    this.art,
    this.scale,
    this.note,
    this.background,
    this.moves = true,
    this.framesPerSecond = 30,
    required this.isInset,
  });

  final IconData icon;
  final String label;
  final String value;

  /// Smaller, after [value].
  final String? unit;

  /// Next to the value.
  final Widget? art;

  /// Below the value.
  final Widget? scale;
  final String? note;

  /// Behind all of it; see [TileSurface].
  final CustomPainter Function(ValueNotifier<double> seconds)? background;
  final bool moves;
  final int framesPerSecond;
  final bool isInset;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final text = theme.textTheme;
    // A picture needs more contrast on it.
    final soft = background == null
        ? colors.onSurfaceVariant
        : colors.onSurface;
    return TileSurface(
      isInset: isInset,
      background: background,
      moves: moves,
      framesPerSecond: framesPerSecond,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TileLabel(icon: icon, label: label, color: soft),
          const SizedBox(height: 8),
          // The tile next to it can be higher: the rest stays at the bottom.
          const Spacer(),
          Row(
            children: [
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text.rich(
                    TextSpan(
                      text: value,
                      children: [
                        if (unit case final unit?)
                          TextSpan(
                            text: ' $unit',
                            style: text.bodyMedium?.copyWith(color: soft),
                          ),
                      ],
                    ),
                    style: text.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: colors.onSurface,
                    ),
                  ),
                ),
              ),
              if (art case final art?) ...[const SizedBox(width: 8), art],
            ],
          ),
          if (scale case final scale?) ...[const SizedBox(height: 10), scale],
          if (note case final note?) ...[
            const SizedBox(height: 8),
            Text(note, style: text.bodySmall?.copyWith(color: soft)),
          ],
        ],
      ),
    );
  }
}

/// Splits `18 km/h` into the number and the unit.
(String, String?) _splitUnit(String text) {
  final space = text.indexOf(' ');
  return space < 0
      ? (text, null)
      : (text.substring(0, space), text.substring(space + 1));
}

/// How hard it rains now, on the colours of the radar.
class RainRateTile extends StatelessWidget {
  const RainRateTile({
    super.key,
    required this.mmPerHour,
    required this.units,
    this.isInset = false,
  });

  final double mmPerHour;
  final WeatherUnits units;
  final bool isInset;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final legend = RadarPalette.of(Theme.of(context).brightness).legend;
    final (value, unit) = _splitUnit(units.rainRate(l10n, mmPerHour));
    return _WeatherTile(
      icon: Symbols.rainy_rounded,
      label: l10n.currentRainLabel,
      value: value,
      unit: unit,
      isInset: isInset,
      scale: _Scale(
        colors: [for (final (_, color) in legend) color],
        hasSteps: true,
        position: _positionOf(mmPerHour, [
          for (final (from, _) in legend) from,
        ]),
      ),
    );
  }

  /// Every colour is as wide, so the scale is not linear. `null` when dry.
  static double? _positionOf(double mmPerHour, List<double> steps) {
    final step = steps.lastIndexWhere((from) => mmPerHour >= from);
    if (step < 0) return null;
    final from = steps[step];
    final to = steps.elementAtOrNull(step + 1) ?? from * 3;
    final part = math.log(mmPerHour / from) / math.log(to / from);
    return (step + part.clamp(0.0, 1.0)) / steps.length;
  }
}

/// How much falls on a day, and how likely that is.
class DayRainTile extends StatelessWidget {
  const DayRainTile({
    super.key,
    required this.mm,
    this.chance,
    required this.units,
    this.isInset = true,
  });

  final double mm;
  final int? chance;
  final WeatherUnits units;
  final bool isInset;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final (value, unit) = _splitUnit(units.rain(l10n, mm));
    return _WeatherTile(
      icon: Symbols.rainy_rounded,
      label: l10n.precipitationLabel,
      value: value,
      unit: unit,
      isInset: isInset,
      note: switch (chance) {
        final chance? => l10n.rainChance(chance),
        null => null,
      },
    );
  }
}

/// How hard the wind blows, and which way.
class WindTile extends StatelessWidget {
  const WindTile({
    super.key,
    this.speed,
    this.gust,
    this.direction,
    required this.units,
    this.isInset = false,
  });

  /// In km/h. Without it the tile is about the [gust].
  final double? speed;
  final double? gust;

  /// Where it comes from.
  final WindDirection? direction;
  final WeatherUnits units;
  final bool isInset;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final average = speed ?? this.gust ?? 0;
    final (value, unit) = _splitUnit(units.speed(l10n, average));
    final gust = speed == null ? null : this.gust;
    final direction = this.direction;
    return _WeatherTile(
      icon: Symbols.air_rounded,
      label: [
        speed == null ? l10n.gustsLabel : l10n.windLabel,
        if (direction != null) _nameOf(l10n, direction),
      ].join(' · '),
      value: value,
      unit: unit,
      isInset: isInset,
      moves: average >= 0.5,
      framesPerSecond: 60,
      background: direction == null
          ? null
          : (seconds) => WindPainter(
              seconds,
              from: direction,
              speed: average,
              gust: this.gust,
              isDark: isDark,
            ),
      note: gust == null ? null : l10n.gustsOf(units.speed(l10n, gust)),
    );
  }

  static String _nameOf(AppLocalizations l10n, WindDirection direction) =>
      l10n.windFrom(direction.name, '').trim();
}

/// The UV index on the colours of the World Health Organization.
class UvTile extends StatelessWidget {
  const UvTile({
    super.key,
    required this.uvIndex,
    this.highestToday,
    this.isInset = false,
  });

  final double uvIndex;

  /// To know in the morning what is still to come.
  final double? highestToday;
  final bool isInset;

  static const _colors = [
    Color(0xFF4CAF50),
    Color(0xFFF2C230),
    Color(0xFFF2852B),
    Color(0xFFDD3A3A),
    Color(0xFF8E4EC6),
  ];

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final index = uvIndex.round();
    return _WeatherTile(
      icon: Symbols.light_mode_rounded,
      label: l10n.uvIndexLabel,
      value: '$index',
      unit: WeatherUtils.uvLevelName(l10n, index),
      isInset: isInset,
      scale: _Scale(colors: _colors, position: (index / 11).clamp(0.0, 1.0)),
      note: switch (highestToday) {
        final highest? => l10n.uvHighestToday(highest.round()),
        null => null,
      },
    );
  }
}

/// The humidity as a drop that is as full.
class HumidityTile extends StatelessWidget {
  const HumidityTile({
    super.key,
    required this.humidity,
    this.temperature,
    this.units = WeatherUnits.metric,
    this.isInset = false,
  });

  /// In %.
  final int humidity;

  /// In °C, for the dew point.
  final double? temperature;
  final WeatherUnits units;
  final bool isInset;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = Theme.of(context).colorScheme;
    final temperature = this.temperature;
    return _WeatherTile(
      icon: Symbols.humidity_percentage_rounded,
      label: l10n.humidityLabel,
      value: WeatherUtils.formatPercent(l10n, humidity),
      isInset: isInset,
      art: CustomPaint(
        size: const Size(32, 42),
        painter: _DropPainter(
          humidity / 100,
          empty: colors.surfaceContainerHighest,
          full: colors.primary,
        ),
      ),
      note: temperature == null || humidity <= 0
          ? null
          : l10n.dewPoint(
              units.degrees(WeatherUtils.dewPoint(temperature, humidity)),
            ),
    );
  }
}

class _DropPainter extends CustomPainter {
  const _DropPainter(this.level, {required this.empty, required this.full});

  final double level;
  final Color empty;
  final Color full;

  @override
  void paint(Canvas canvas, Size size) {
    final drop = WeatherShapes.drop(Offset.zero & size);
    canvas
      ..drawPath(drop, Paint()..color = empty)
      ..clipPath(drop);
    final top = size.height * (1 - level.clamp(0.0, 1.0));
    void water(double shift, double opacity) {
      final path = Path()..moveTo(0, size.height);
      for (var x = 0.0; x <= size.width; x++) {
        path.lineTo(
          x,
          top + 1.6 * math.sin(x / size.width * 2 * math.pi + shift),
        );
      }
      path
        ..lineTo(size.width, size.height)
        ..close();
      canvas.drawPath(path, Paint()..color = full.withValues(alpha: opacity));
    }

    water(math.pi, 0.45);
    water(0, 0.85);
  }

  @override
  bool shouldRepaint(_DropPainter old) =>
      old.level != level || old.empty != empty || old.full != full;
}

/// A bar in [colors] with a mark at [position] (0 to 1).
class _Scale extends StatelessWidget {
  const _Scale({
    required this.colors,
    required this.position,
    this.hasSteps = false,
  });

  final List<Color> colors;

  /// `null` for no mark.
  final double? position;

  /// Whether every colour stands on its own, instead of running into the next.
  final bool hasSteps;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: const Size(double.infinity, 14),
    painter: _ScalePainter(
      this,
      mark: Theme.of(context).colorScheme.onSurface,
      surface: Theme.of(context).colorScheme.surfaceContainerLowest,
    ),
  );
}

class _ScalePainter extends CustomPainter {
  const _ScalePainter(this.scale, {required this.mark, required this.surface});

  final _Scale scale;
  final Color mark;
  final Color surface;

  @override
  void paint(Canvas canvas, Size size) {
    final colors = scale.colors;
    final position = scale.position;
    final bar = Rect.fromLTWH(0, size.height / 2 - 3, size.width, 6);
    // Without a mark the colours step back.
    final opacity = position == null ? 0.35 : 1.0;
    canvas
      ..save()
      ..clipRRect(RRect.fromRectAndRadius(bar, const Radius.circular(3)));
    if (scale.hasSteps) {
      final width = bar.width / colors.length;
      for (final (i, color) in colors.indexed) {
        canvas.drawRect(
          Rect.fromLTWH(i * width, bar.top, width, bar.height),
          Paint()..color = color.withValues(alpha: opacity),
        );
      }
    } else {
      canvas.drawRect(
        bar,
        Paint()..shader = LinearGradient(colors: colors).createShader(bar),
      );
    }
    canvas.restore();
    if (position == null) return;
    final radius = size.height / 2;
    final center = Offset(
      radius + position * (size.width - 2 * radius),
      size.height / 2,
    );
    canvas
      ..drawCircle(center, radius, Paint()..color = mark)
      ..drawCircle(center, radius - 2.5, Paint()..color = surface);
  }

  @override
  bool shouldRepaint(_ScalePainter old) =>
      old.scale.position != scale.position ||
      old.scale.colors != scale.colors ||
      old.mark != mark ||
      old.surface != surface;
}
