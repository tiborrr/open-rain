import 'dart:math' as math;

import 'package:clock/clock.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/models/weather_models.dart';
import '../l10n/l10n.dart';
import '../theme.dart';
import '../utils/clock_format.dart';
import '../utils/weather_units.dart';
import '../utils/weather_utils.dart';
import 'section_header.dart';

/// Below this chance (%) the forecast shows no rain chance: a column of
/// zeros hides the hours that matter.
const _minShownRainChance = 5;

class HourlyForecastList extends StatelessWidget {
  final HourlyForecast forecast;
  final Duration utcOffset;
  final DateTime localNow;
  final WeatherUnits units;

  const HourlyForecastList({
    super.key,
    required this.forecast,
    required this.utcOffset,
    required this.localNow,
    this.units = WeatherUnits.metric,
  });

  @override
  Widget build(BuildContext context) {
    // Find the first index that is not in the past (current hour or later).
    // [localNow] holds the location's wall time in a UTC DateTime, like
    // `t.add(utcOffset)` below, so build the hour as UTC too. A device-local
    // DateTime would be off by the device's own UTC offset.
    final nowHour = DateTime.utc(
      localNow.year,
      localNow.month,
      localNow.day,
      localNow.hour,
    );
    final start = forecast.times.indexWhere(
      (t) => !t.add(utcOffset).isBefore(nowHour),
    );
    // Only hours that are over (very old weather): show nothing.
    if (start < 0) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(context.l10n.next24Hours),
        const SizedBox(height: 12),
        // One card around the strip, like the 14-day outlook. Separate tinted
        // tiles per hour looked like buttons.
        Container(
          width: double.infinity,
          decoration: AppTheme.card(context),
          clipBehavior: Clip.antiAlias,
          // Not a ListView: that needs a fixed height, which large text
          // would not fit.
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 16),
            child: Row(
              children: [
                for (
                  var i = start;
                  i < math.min(start + 24, forecast.times.length);
                  i++
                )
                  _buildHour(context, i, nowHour),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildHour(BuildContext context, int index, DateTime nowHour) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final time = forecast.times[index].add(utcOffset);
    final isNow = time.isAtSameMomentAs(nowHour);
    final code = forecast.weatherCodes[index];
    final isDay = forecast.isDayAt(index);

    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Column(
          children: [
            Text(
              ClockFormat.of(context).hour(time),
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: isNow ? FontWeight.bold : null,
                color: isNow
                    ? theme.colorScheme.onSurface
                    : theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 10),
            Icon(
              WeatherUtils.getWeatherIcon(code, isDay: isDay),
              color: WeatherUtils.getWeatherColor(
                code,
                brightness: theme.brightness,
                isDay: isDay,
              ),
              size: 28,
              semanticLabel: WeatherUtils.getWeatherDescription(l10n, code),
            ),
            const SizedBox(height: 2),
            _RainChance(
              forecast.rainChanceAt(index),
              radarCode: forecast.onRadar.contains(index) ? code : null,
            ),
            const SizedBox(height: 6),
            Text(
              '${units.degrees(forecast.temperatures[index])}°',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The chance of rain, or just "Rain" when the radar sees it. An empty line of
/// the same height when the chance is small.
class _RainChance extends StatelessWidget {
  const _RainChance(this.chance, {required this.radarCode});

  final int? chance;

  /// The weather code, when that comes from the radar.
  final int? radarCode;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final (text, label) = switch ((radarCode, chance)) {
      (final code?, _) => switch (PrecipitationType.ofCode(code)) {
        PrecipitationType.snow => (
          l10n.snowShort,
          '${l10n.snowShort}, ${l10n.seenOnRadar}',
        ),
        _ => (l10n.rainShort, '${l10n.rainShort}, ${l10n.seenOnRadar}'),
      },
      (_, final chance?) when chance >= _minShownRainChance => (
        WeatherUtils.formatPercent(l10n, chance),
        l10n.rainChance(chance),
      ),
      _ => ('', null),
    };
    return Text(
      text,
      semanticsLabel: label,
      style: theme.textTheme.bodySmall?.copyWith(
        fontWeight: FontWeight.w600,
        color: theme.colorScheme.primary,
      ),
    );
  }
}

class DailyForecastList extends StatefulWidget {
  final DailyForecast forecast;
  final Duration utcOffset;
  final WeatherUnits units;

  /// The current time; only tests set it.
  final DateTime? nowUtc;

  const DailyForecastList({
    super.key,
    required this.forecast,
    required this.utcOffset,
    this.units = WeatherUnits.metric,
    this.nowUtc,
  });

  @override
  State<DailyForecastList> createState() => _DailyForecastListState();
}

class _DailyForecastListState extends State<DailyForecastList> {
  static const _collapsedCount = 5;
  bool _isExpanded = false;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final localNow = (widget.nowUtc ?? clock.now().toUtc()).add(
      widget.utcOffset,
    );
    final today = DateTime.utc(localNow.year, localNow.month, localNow.day);
    // Older weather can start with days that are over.
    final days = [
      for (var i = 0; i < widget.forecast.times.length; i++)
        if (!widget.forecast.times[i].add(widget.utcOffset).isBefore(today)) i,
    ];
    if (days.isEmpty) return const SizedBox.shrink();
    final hiddenCount = days.length - _collapsedCount;
    final shown = _isExpanded ? days : days.take(_collapsedCount).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(l10n.dailyOutlookHeading),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
          decoration: AppTheme.card(context),
          child: Column(
            children: [
              for (final (row, index) in shown.indexed) ...[
                if (row > 0) const Divider(),
                _buildDay(context, index, today),
              ],
            ],
          ),
        ),
        if (hiddenCount > 0)
          Center(
            child: TextButton.icon(
              onPressed: () => setState(() => _isExpanded = !_isExpanded),
              icon: Icon(
                _isExpanded
                    ? Icons.keyboard_arrow_up
                    : Icons.keyboard_arrow_down,
                size: 20,
              ),
              label: Text(
                _isExpanded
                    ? l10n.showLess
                    : l10n.showRemainingDays(hiddenCount),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildDay(BuildContext context, int index, DateTime today) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final forecast = widget.forecast;
    final date = forecast.times[index].add(widget.utcOffset);
    final name = switch (date.difference(today).inDays) {
      0 => l10n.today,
      1 => l10n.tomorrow,
      _ => DateFormat.E(l10n.localeName).addPattern('d').format(date),
    };
    final code = forecast.weatherCodes[index];
    final sum = forecast.precipitationSumAt(index);
    final scaler = MediaQuery.textScalerOf(context);
    // Large text needs the width: the row becomes two lines.
    final isLargeText = scaler.scale(10) > 13;

    final nameText = Text(
      name,
      style: theme.textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
    );
    final icon = Icon(
      WeatherUtils.getWeatherIcon(code),
      color: WeatherUtils.getWeatherColor(code, brightness: theme.brightness),
      size: 26,
      semanticLabel: WeatherUtils.getWeatherDescription(l10n, code),
    );
    final chance = _RainChance(
      forecast.rainChanceAt(index),
      radarCode: forecast.onRadar.contains(index) ? code : null,
    );
    final rain = Wrap(
      spacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        // Not in the narrow column of large text: that has no columns.
        if (isLargeText)
          chance
        else
          ConstrainedBox(
            constraints: BoxConstraints(minWidth: scaler.scale(40)),
            child: chance,
          ),
        if (sum != null &&
            (sum >= 0.1 ||
                (forecast.rainChanceAt(index) ?? 0) >= likelyRainChance)) ...[
          Text(
            sum < 0.1
                ? '< ${widget.units.rain(l10n, 0.1)}'
                : widget.units.rain(l10n, sum),
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
    final temperatures = Semantics(
      label: l10n.highAndLow(
        widget.units.temperature(forecast.maxTemps[index]),
        widget.units.temperature(forecast.minTemps[index]),
      ),
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '${widget.units.degrees(forecast.maxTemps[index])}°',
            style: theme.textTheme.bodyLarge?.copyWith(
              fontWeight: FontWeight.bold,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(width: 10),
          SizedBox(
            // The highs stay in line, also next to "-12°".
            width: isLargeText ? null : scaler.scale(34),
            child: Text(
              '${widget.units.degrees(forecast.minTemps[index])}°',
              textAlign: TextAlign.end,
              style: theme.textTheme.bodyLarge?.copyWith(
                color: colors.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );

    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: isLargeText
            ? SizedBox(
                width: double.infinity,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    nameText,
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 12,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [icon, temperatures, rain],
                    ),
                  ],
                ),
              )
            : Row(
                children: [
                  _cell(4, Alignment.centerLeft, nameText),
                  const SizedBox(width: 8),
                  icon,
                  const SizedBox(width: 8),
                  _cell(5, Alignment.centerLeft, rain),
                  const SizedBox(width: 8),
                  _cell(3, Alignment.centerRight, temperatures),
                ],
              ),
      ),
    );
  }

  /// Shrinks a text that is a little too wide, such as a long day name.
  static Widget _cell(int flex, Alignment alignment, Widget child) => Expanded(
    flex: flex,
    child: FittedBox(fit: BoxFit.scaleDown, alignment: alignment, child: child),
  );
}
