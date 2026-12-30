import 'dart:math' as math;

import 'package:clock/clock.dart';
import 'package:intl/intl.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/models/weather_models.dart';
import '../l10n/l10n.dart';
import '../theme.dart';
import '../utils/clock_format.dart';
import '../utils/weather_units.dart';
import '../utils/weather_utils.dart';
import 'section_header.dart';
import 'weather_stats.dart';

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
            _RainChance(forecast.rainChanceAt(index)),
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

/// The chance of rain. An empty line of the same height when it is small.
class _RainChance extends StatelessWidget {
  const _RainChance(this.chance);

  final int? chance;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final chance = this.chance;
    final isShown = chance != null && chance >= _minShownRainChance;
    return Text(
      isShown ? WeatherUtils.formatPercent(l10n, chance) : '',
      semanticsLabel: isShown ? l10n.rainChance(chance) : null,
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

  /// The day whose details are shown.
  DateTime? _openDay;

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
          decoration: AppTheme.card(context),
          clipBehavior: Clip.antiAlias,
          // Shows the ripple of a tapped day on top of the card.
          child: Material(
            type: MaterialType.transparency,
            child: Column(
              children: [
                for (final (row, index) in shown.indexed) ...[
                  if (row > 0) const Divider(indent: 20, endIndent: 20),
                  _buildDay(context, index, today),
                  if (widget.forecast.times[index] == _openDay)
                    _buildDetails(context, index),
                ],
              ],
            ),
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
    final chance = _RainChance(forecast.rainChanceAt(index));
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

    final isOpen = forecast.times[index] == _openDay;
    final arrow = Icon(
      isOpen ? Icons.expand_less : Icons.expand_more,
      size: 20,
      color: colors.onSurfaceVariant,
    );
    final content = Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 12, 14),
      child: isLargeText
          ? SizedBox(
              width: double.infinity,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(child: nameText),
                      arrow,
                    ],
                  ),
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
                const SizedBox(width: 4),
                arrow,
              ],
            ),
    );
    return MergeSemantics(
      child: Semantics(
        button: true,
        expanded: isOpen,
        child: InkWell(
          onTap: () =>
              setState(() => _openDay = isOpen ? null : forecast.times[index]),
          child: content,
        ),
      ),
    );
  }

  /// Everything about one day, under its row.
  Widget _buildDetails(BuildContext context, int index) {
    final l10n = context.l10n;
    final units = widget.units;
    final forecast = widget.forecast;
    final day = forecast.detailsAt(index);
    final chance = forecast.rainChanceAt(index);
    final summary = [
      WeatherUtils.getWeatherDescription(l10n, forecast.weatherCodes[index]),
      l10n.highAndLow(
        units.temperature(forecast.maxTemps[index]),
        units.temperature(forecast.minTemps[index]),
      ),
      if (chance != null) l10n.rainChance(chance),
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(summary, style: Theme.of(context).textTheme.bodyMedium),
          const SizedBox(height: 16),
          WeatherStatGrid([
            if (day.windSpeed case final wind?)
              WeatherStat(
                icon: Symbols.air_rounded,
                label: l10n.windLabel,
                value: switch (day.windDirection) {
                  final direction? => l10n.windFrom(
                    direction.name,
                    units.speed(l10n, wind),
                  ),
                  null => units.speed(l10n, wind),
                },
              ),
            if (day.windGust case final gust?)
              WeatherStat(
                icon: Symbols.airwave_rounded,
                label: l10n.gustsLabel,
                value: units.speed(l10n, gust),
              ),
            if (day.humidity case final humidity?)
              WeatherStat(
                icon: Symbols.humidity_percentage_rounded,
                label: l10n.humidityLabel,
                value: WeatherUtils.formatPercent(l10n, humidity),
              ),
            if (day.uvIndex case final uvIndex?)
              WeatherStat(
                icon: Symbols.light_mode_rounded,
                label: l10n.uvIndexLabel,
                value: WeatherUtils.formatUvIndex(l10n, uvIndex),
              ),
            ...sunTimeStats(context, day, widget.utcOffset),
          ]),
        ],
      ),
    );
  }

  /// Shrinks a text that is a little too wide, such as a long day name.
  static Widget _cell(int flex, Alignment alignment, Widget child) => Expanded(
    flex: flex,
    child: FittedBox(fit: BoxFit.scaleDown, alignment: alignment, child: child),
  );
}
