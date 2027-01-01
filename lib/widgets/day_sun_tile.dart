import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../l10n/l10n.dart';
import '../utils/clock_format.dart';
import '../utils/sun_path.dart';
import 'weather_tiles.dart';

/// From sunrise to sunset on a day in the forecast, with the time between them.
class DaySunTile extends StatelessWidget {
  const DaySunTile({super.key, required this.path, required this.utcOffset});

  final SunPath path;
  final Duration utcOffset;

  static const _gap = 8.0;
  static const _shortestLine = 8.0;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final format = ClockFormat.of(context);
    final soft = theme.textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
    );
    final strong = theme.textTheme.headlineSmall?.copyWith(
      fontWeight: FontWeight.w700,
      color: colors.onSurface,
    );
    final sunrise = format.time(path.sunrise.add(utcOffset));
    final sunset = format.time(path.sunset.add(utcOffset));
    final length = l10n.hoursAndMinutes(
      path.daylight.inHours,
      path.daylight.inMinutes % 60,
    );
    final daylight = l10n.daylightTotal(length);

    // `AM` and `PM` are small, as the units in the other tiles.
    TextSpan time(String time) {
      final space = time.indexOf(RegExp(r'\s'));
      if (space < 0) return TextSpan(text: time, style: strong);
      return TextSpan(
        text: time.substring(0, space),
        style: strong,
        children: [TextSpan(text: time.substring(space), style: soft)],
      );
    }

    double widthOf(TextSpan span) => TextPainter.computeWidth(
      text: span,
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    );

    Widget labelled(String label, String clock) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: soft),
        Text.rich(time(clock)),
      ],
    );

    final timesWidth = widthOf(time(sunrise)) + widthOf(time(sunset));
    final lengthWidth = widthOf(TextSpan(text: length, style: soft));
    final labelsWidth =
        widthOf(TextSpan(text: l10n.sunriseLabel, style: soft)) +
        widthOf(TextSpan(text: l10n.sunsetLabel, style: soft));
    final neededWidth = math.max(
      labelsWidth + _gap,
      // A piece of the line, and the space around it, on both sides.
      timesWidth + lengthWidth + 2 * (_gap + _shortestLine + _gap),
    );

    final content = LayoutBuilder(
      builder: (context, constraints) => constraints.maxWidth < neededWidth
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: double.infinity,
                  // Below each other when also the times alone do not fit.
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: _gap,
                    runSpacing: 8,
                    children: [
                      labelled(l10n.sunriseLabel, sunrise),
                      labelled(l10n.sunsetLabel, sunset),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Text(daylight, style: soft),
              ],
            )
          : Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(l10n.sunriseLabel, style: soft),
                    Text(l10n.sunsetLabel, style: soft),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  spacing: _gap,
                  children: [
                    Text.rich(time(sunrise)),
                    Expanded(
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          const _SunLine(),
                          // In the colour of the tile, to break the line.
                          Container(
                            color: colors.surfaceContainerLow,
                            padding: const EdgeInsets.symmetric(
                              horizontal: _gap,
                            ),
                            child: Text(length, style: soft, maxLines: 1),
                          ),
                        ],
                      ),
                    ),
                    Text.rich(time(sunset)),
                  ],
                ),
              ],
            ),
    );

    return TileSurface(
      isInset: true,
      // Each time right after its label, which is not the order on the screen.
      child: Semantics(
        label:
            '${l10n.sunriseLabel} $sunrise\n'
            '${l10n.sunsetLabel} $sunset\n'
            '$daylight',
        excludeSemantics: true,
        child: content,
      ),
    );
  }
}

/// From the yellow of the morning to the orange of the evening.
class _SunLine extends StatelessWidget {
  const _SunLine();

  @override
  Widget build(BuildContext context) => Container(
    height: 2,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(1),
      gradient: LinearGradient(
        colors: switch (Theme.of(context).brightness) {
          Brightness.dark => const [Color(0xFFF6BE55), Color(0xFFF08A54)],
          Brightness.light => const [Color(0xFFE59A12), Color(0xFFD9652B)],
        },
      ),
    ),
  );
}
