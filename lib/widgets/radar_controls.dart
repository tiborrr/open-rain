import 'package:material_ui/material_ui.dart';

import '../controllers/radar_controller.dart';
import '../l10n/l10n.dart';
import '../utils/clock_format.dart';

/// The time of the radar image and the play button. At the top of the card that
/// the map is on: with the chart when they share one, or else the map's own.
class RadarControls extends StatelessWidget {
  const RadarControls({
    super.key,
    required this.controller,
    required this.utcOffset,
    required this.isRadarLoading,
  });

  final RadarController controller;
  final Duration utcOffset;
  final bool isRadarLoading;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) => _build(context),
  );

  Widget _build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final hasRadar = controller.frames.isNotEmpty && controller.hasImages;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Not on the chart's line: the line would run through it, and it
        // would cover "now".
        if (controller.currentFrame case final frame? when hasRadar)
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                ClockFormat.of(context).time(frame.time.add(utcOffset)),
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: colors.primary,
                ),
              ),
              // The heading needs the width when the text is large.
              if (MediaQuery.textScalerOf(context).scale(10) <= 13)
                Text(
                  frame.isMeasured ? l10n.radarMeasured : l10n.radarForecast,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
            ],
          ),
        if (isRadarLoading && controller.frames.isEmpty)
          IconButton(
            tooltip: l10n.loadingRadar,
            onPressed: null,
            icon: SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: colors.primary,
              ),
            ),
          )
        else if (!controller.hasImages)
          // As high as the button, or the chart would jump.
          const SizedBox(height: kMinInteractiveDimension)
        else
          IconButton(
            tooltip: controller.isPlaying ? l10n.pauseRadar : l10n.playRadar,
            icon: controller.isWaiting
                ? SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: colors.primary,
                      semanticsLabel: l10n.loadingRadar,
                    ),
                  )
                : Icon(controller.isPlaying ? Icons.pause : Icons.play_arrow),
            color: colors.primary,
            onPressed: hasRadar ? controller.togglePlay : null,
          ),
      ],
    );
  }
}
