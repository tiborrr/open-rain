import 'package:clock/clock.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../domain/models/knmi_warning.dart';
import '../l10n/l10n.dart';
import '../theme.dart';
import '../utils/clock_format.dart';

/// Displays an official KNMI weather warning (Code yellow, orange or red).
///
/// Compact by default so the rain outlook and radar stay above the fold; tap to
/// reveal the full official KNMI description, advice and link.
class KnmiWarningCard extends StatefulWidget {
  const KnmiWarningCard({
    super.key,
    required this.warning,
    required this.utcOffset,
  });

  final KnmiWarning warning;
  final Duration utcOffset;

  @override
  State<KnmiWarningCard> createState() => _KnmiWarningCardState();
}

class _KnmiWarningCardState extends State<KnmiWarningCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final palette = _paletteFor(widget.warning.level, isDark: isDark);
    final text = widget.warning.textFor(l10n.localeName);
    final title = _titleFor(l10n, text);
    final description = text?.description.trim() ?? '';
    final instruction = text?.instruction?.trim();
    final webUrl = widget.warning.webUrl;
    final showDescription =
        description.isNotEmpty && description != title;
    final hasDetails =
        showDescription ||
        (instruction != null && instruction.isNotEmpty) ||
        webUrl != null;

    final nowUtc = clock.now().toUtc();
    final timeLabel = _formatWindow(context, nowUtc);
    final issuer = widget.warning.displayIssuer;
    final sourceLabel = switch (text?.areaName?.trim()) {
      final area? when area.isNotEmpty => '$issuer · $area',
      _ => issuer,
    };
    final levelLabel = widget.warning.isKnmi
        ? switch (widget.warning.level) {
            KnmiWarningLevel.yellow => l10n.knmiCodeYellow,
            KnmiWarningLevel.orange => l10n.knmiCodeOrange,
            KnmiWarningLevel.red => l10n.knmiCodeRed,
          }
        : switch (widget.warning.level) {
            KnmiWarningLevel.yellow => l10n.warningLevelYellow,
            KnmiWarningLevel.orange => l10n.warningLevelAmber,
            KnmiWarningLevel.red => l10n.warningLevelRed,
          };

    final content = Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Icon(
                  _iconFor(widget.warning.phenomenon),
                  color: palette.foreground,
                  size: 26,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: palette.badgeBackground,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            levelLabel,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: palette.badgeForeground,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        Text(
                          sourceLabel,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: palette.foreground.withValues(alpha: 0.85),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      title,
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: palette.foreground,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (timeLabel != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        timeLabel,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: palette.foreground.withValues(alpha: 0.85),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (hasDetails)
                Padding(
                  padding: const EdgeInsets.only(left: 4),
                  child: AnimatedRotation(
                    turns: _expanded ? 0.5 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: Icon(
                      Icons.expand_more,
                      color: palette.foreground,
                      size: 22,
                    ),
                  ),
                ),
            ],
          ),
          if (_expanded && hasDetails) ...[
            const SizedBox(height: 10),
            Divider(color: palette.border.withValues(alpha: 0.45)),
            const SizedBox(height: 10),
            if (showDescription)
              Text(
                description,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: palette.foreground,
                ),
              ),
            if (instruction != null && instruction.isNotEmpty) ...[
              if (showDescription) const SizedBox(height: 8),
              Text(
                instruction,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: palette.foreground,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            if (webUrl != null) ...[
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  style: TextButton.styleFrom(
                    foregroundColor: palette.foreground,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: () => launchUrl(
                    Uri.parse(webUrl),
                    mode: LaunchMode.externalApplication,
                  ),
                  icon: const Icon(Icons.open_in_new, size: 16),
                  label: Text(
                    widget.warning.isKnmi
                        ? l10n.knmiMoreInfo
                        : l10n.warningMoreInfo(issuer),
                  ),
                ),
              ),
            ],
          ],
        ],
      ),
    );

    return Semantics(
      container: true,
      liveRegion: true,
      expanded: hasDetails ? _expanded : null,
      button: hasDetails,
      child: Container(
        width: double.infinity,
        decoration: BoxDecoration(
          color: palette.background,
          borderRadius: BorderRadius.circular(AppTheme.borderRadius),
          border: Border.all(color: palette.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: Material(
          type: MaterialType.transparency,
          child: hasDetails
              ? InkWell(
                  onTap: () => setState(() => _expanded = !_expanded),
                  child: content,
                )
              : content,
        ),
      ),
    );
  }

  String _titleFor(AppLocalizations l10n, KnmiWarningText? text) {
    final headline = text?.headline.trim() ?? '';
    if (headline.isNotEmpty) return headline;
    final event = text?.event.trim() ?? '';
    if (event.isNotEmpty) return event;
    return switch (widget.warning.phenomenon) {
      KnmiWarningPhenomenon.wind => l10n.knmiPhenomenonWind,
      KnmiWarningPhenomenon.snowIce => l10n.knmiPhenomenonSnowIce,
      KnmiWarningPhenomenon.thunderstorm => l10n.knmiPhenomenonThunderstorm,
      KnmiWarningPhenomenon.fog => l10n.knmiPhenomenonFog,
      KnmiWarningPhenomenon.heat => l10n.knmiPhenomenonHeat,
      KnmiWarningPhenomenon.cold => l10n.knmiPhenomenonCold,
      KnmiWarningPhenomenon.coastal => l10n.knmiPhenomenonCoastal,
      KnmiWarningPhenomenon.forestFire => l10n.knmiPhenomenonForestFire,
      KnmiWarningPhenomenon.rain => l10n.knmiPhenomenonRain,
      KnmiWarningPhenomenon.other => l10n.knmiPhenomenonWeather,
    };
  }

  String? _formatWindow(BuildContext context, DateTime nowUtc) {
    final clockFormat = ClockFormat.of(context);
    if (!widget.warning.hasExplicitEnd) {
      if (widget.warning.isActiveAt(nowUtc)) return null;
      final from = clockFormat.at(
        widget.warning.onset,
        utcOffset: widget.utcOffset,
        nowUtc: nowUtc,
      );
      return context.l10n.knmiWarningFrom(from);
    }
    final until = clockFormat.at(
      widget.warning.expires,
      utcOffset: widget.utcOffset,
      nowUtc: nowUtc,
    );
    if (widget.warning.isActiveAt(nowUtc)) {
      return context.l10n.knmiWarningUntil(until);
    }
    final from = clockFormat.at(
      widget.warning.onset,
      utcOffset: widget.utcOffset,
      nowUtc: nowUtc,
    );
    return context.l10n.knmiWarningWindow(from, until);
  }

  static IconData _iconFor(KnmiWarningPhenomenon phenomenon) =>
      switch (phenomenon) {
        KnmiWarningPhenomenon.wind => Icons.air,
        KnmiWarningPhenomenon.snowIce => Icons.ac_unit,
        KnmiWarningPhenomenon.thunderstorm => Icons.thunderstorm_outlined,
        KnmiWarningPhenomenon.fog => Icons.foggy,
        KnmiWarningPhenomenon.heat => Icons.thermostat,
        KnmiWarningPhenomenon.cold => Icons.severe_cold,
        KnmiWarningPhenomenon.coastal => Icons.waves,
        KnmiWarningPhenomenon.forestFire => Icons.local_fire_department_outlined,
        KnmiWarningPhenomenon.rain => Icons.water_drop_outlined,
        KnmiWarningPhenomenon.other => Icons.warning_amber_rounded,
      };

  static _WarningPalette _paletteFor(
    KnmiWarningLevel level, {
    required bool isDark,
  }) => switch ((level, isDark)) {
    (KnmiWarningLevel.yellow, false) => const _WarningPalette(
      background: Color(0xFFFEF3C7),
      foreground: Color(0xFF4A3500),
      border: Color(0xFFE0A800),
      badgeBackground: Color(0xFFF5C400),
      badgeForeground: Color(0xFF2B1F00),
    ),
    (KnmiWarningLevel.yellow, true) => const _WarningPalette(
      background: Color(0xFF423207),
      foreground: Color(0xFFFDECB4),
      border: Color(0xFFC29200),
      badgeBackground: Color(0xFFF5C400),
      badgeForeground: Color(0xFF2B1F00),
    ),
    (KnmiWarningLevel.orange, false) => const _WarningPalette(
      background: Color(0xFFFFE5CC),
      foreground: Color(0xFF522100),
      border: Color(0xFFE06D1A),
      badgeBackground: Color(0xFFD95B00),
      badgeForeground: Colors.white,
    ),
    (KnmiWarningLevel.orange, true) => const _WarningPalette(
      background: Color(0xFF4D2308),
      foreground: Color(0xFFFFDEC2),
      border: Color(0xFFD96B1C),
      badgeBackground: Color(0xFFE06000),
      badgeForeground: Colors.white,
    ),
    (KnmiWarningLevel.red, false) => const _WarningPalette(
      background: Color(0xFFFFDAD6),
      foreground: Color(0xFF410002),
      border: Color(0xFFD32F2F),
      badgeBackground: Color(0xFFC62828),
      badgeForeground: Colors.white,
    ),
    (KnmiWarningLevel.red, true) => const _WarningPalette(
      background: Color(0xFF5C1116),
      foreground: Color(0xFFFFDAD6),
      border: Color(0xFFE53935),
      badgeBackground: Color(0xFFD32F2F),
      badgeForeground: Colors.white,
    ),
  };
}

class _WarningPalette {
  const _WarningPalette({
    required this.background,
    required this.foreground,
    required this.border,
    required this.badgeBackground,
    required this.badgeForeground,
  });

  final Color background;
  final Color foreground;
  final Color border;
  final Color badgeBackground;
  final Color badgeForeground;
}
