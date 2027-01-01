import 'dart:math' as math;

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/models/weather_models.dart';
import '../l10n/l10n.dart';
import '../theme.dart';
import '../utils/clock_format.dart';
import '../utils/temperature_colors.dart';
import '../utils/weather_units.dart';
import '../utils/weather_utils.dart';
import 'living_background.dart';
import 'section_header.dart';
import 'sun_tile.dart';
import 'weather_glyph.dart';
import 'weather_tiles.dart';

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
    final temperatures = forecast.temperatures.sublist(
      start,
      math.min(start + 24, forecast.times.length),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(context.l10n.next24Hours),
        const SizedBox(height: 12),
        // One card around the strip, like the 14-day outlook. Separate tinted
        // tiles per hour looked like buttons.
        LivingClock(
          builder: (context, seconds) => Container(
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
                  for (var i = 0; i < temperatures.length; i++)
                    _buildHour(
                      context,
                      start + i,
                      nowHour,
                      temperatures,
                      i,
                      seconds,
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildHour(
    BuildContext context,
    int index,
    DateTime nowHour,
    List<double> temperatures,
    int column,
    ValueListenable<double> seconds,
  ) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final time = forecast.times[index].add(utcOffset);
    final isNow = time.isAtSameMomentAs(nowHour);
    final code = forecast.weatherCodes[index];
    final isDay = forecast.isDayAt(index);

    return MergeSemantics(
      child: SizedBox(
        // Every hour is as wide, for the line through the temperatures.
        width: MediaQuery.textScalerOf(context).scale(60),
        child: Column(
          children: [
            Text(
              ClockFormat.of(context).hour(time),
              maxLines: 1,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: isNow ? FontWeight.bold : null,
                color: isNow
                    ? theme.colorScheme.onSurface
                    : theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 10),
            WeatherGlyph(
              code,
              isDay: isDay,
              seconds: seconds,
              // Or the same rain falls in every hour of a row.
              ahead: time.hour * 7.3,
              size: 32,
              semanticLabel: WeatherUtils.getWeatherDescription(l10n, code),
            ),
            const SizedBox(height: 2),
            _RainChance(forecast.rainChanceAt(index)),
            const SizedBox(height: 6),
            _HourTemperature(
              temperatures,
              column,
              text: '${units.degrees(forecast.temperatures[index])}°',
            ),
          ],
        ),
      ),
    );
  }
}

/// The temperature of one hour, on its part of the line through all of them.
class _HourTemperature extends StatelessWidget {
  const _HourTemperature(this.temperatures, this.column, {required this.text});

  final List<double> temperatures;
  final int column;
  final String text;

  /// How far the line goes up and down.
  static const _range = 30.0;
  static const _bottom = 6.0;

  /// From the bottom, for each of [temperatures].
  List<double> get _heights {
    final low = temperatures.reduce(math.min);
    final high = temperatures.reduce(math.max);
    // A degree of difference is no mountain.
    final span = math.max(high - low, 5);
    final middle = (high + low) / 2;
    return [
      for (final t in temperatures)
        _bottom + _range * (0.5 + (t - middle) / span),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final heights = _heights;
    final textHeight = MediaQuery.textScalerOf(context).scale(24);
    return SizedBox(
      width: double.infinity,
      height: _bottom + _range + 8 + textHeight,
      child: CustomPaint(
        painter: _TemperatureLinePainter(
          heights,
          [for (final t in temperatures) temperatureColor(t)],
          column,
          surface: Theme.of(context).colorScheme.surfaceContainerLowest,
        ),
        child: Padding(
          padding: EdgeInsets.only(bottom: heights[column] + 8),
          child: Align(
            alignment: Alignment.bottomCenter,
            child: Text(
              text,
              maxLines: 1,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
                height: 1.3,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TemperatureLinePainter extends CustomPainter {
  const _TemperatureLinePainter(
    this.heights,
    this.colors,
    this.column, {
    required this.surface,
  });

  final List<double> heights;
  final List<Color> colors;
  final int column;
  final Color surface;

  @override
  void paint(Canvas canvas, Size size) {
    final width = size.width;
    Offset at(int i) =>
        Offset((i - column + 0.5) * width, size.height - heights[i]);
    canvas
      ..save()
      ..clipRect(Offset.zero & size);
    // To the hour before and after; the rest is outside this column.
    for (final i in [column - 1, column]) {
      if (i < 0 || i + 1 >= heights.length) continue;
      final (from, to) = (at(i), at(i + 1));
      final half = Offset(width / 2, 0);
      canvas.drawPath(
        Path()
          ..moveTo(from.dx, from.dy)
          ..cubicTo(
            from.dx + half.dx,
            from.dy,
            to.dx - half.dx,
            to.dy,
            to.dx,
            to.dy,
          ),
        Paint()
          ..shader = LinearGradient(
            colors: [colors[i], colors[i + 1]],
          ).createShader(Rect.fromLTRB(from.dx, 0, to.dx, size.height))
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3,
      );
    }
    canvas
      ..restore()
      ..drawCircle(at(column), 5, Paint()..color = surface)
      ..drawCircle(at(column), 3.5, Paint()..color = colors[column]);
  }

  @override
  bool shouldRepaint(_TemperatureLinePainter old) =>
      !listEquals(old.heights, heights) ||
      !listEquals(old.colors, colors) ||
      old.column != column ||
      old.surface != surface;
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
    // Of all days, so the bars stay when more of them are shown.
    final range = (
      days.map((i) => widget.forecast.minTemps[i]).reduce(math.min),
      days.map((i) => widget.forecast.maxTemps[i]).reduce(math.max),
    );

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
            // One clock for all icons.
            child: LivingClock(
              builder: (context, seconds) => Column(
                children: [
                  for (final (row, index) in shown.indexed) ...[
                    if (row > 0) const Divider(indent: 20, endIndent: 20),
                    _buildDay(context, index, today, range, seconds),
                    if (widget.forecast.times[index] == _openDay)
                      _buildDetails(context, index, seconds),
                  ],
                ],
              ),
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

  Widget _buildDay(
    BuildContext context,
    int index,
    DateTime today,
    (double, double) range,
    ValueNotifier<double> seconds,
  ) {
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
    final icon = WeatherGlyph(
      code,
      rainAndSnow: forecast.rainAndSnowAt(index),
      seconds: seconds,
      size: 32,
      semanticLabel: _describe(
        l10n,
        code,
        rainAndSnow: forecast.rainAndSnowAt(index),
      ),
    );
    final chance = _RainChance(forecast.rainChanceAt(index));
    final amount =
        sum != null &&
            (sum >= 0.1 ||
                (forecast.rainChanceAt(index) ?? 0) >= likelyRainChance)
        ? Text(
            sum < 0.1
                ? '< ${widget.units.rain(l10n, 0.1)}'
                : widget.units.rain(l10n, sum),
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          )
        : null;
    final hasChance =
        (forecast.rainChanceAt(index) ?? 0) >= _minShownRainChance;
    final rain = isLargeText
        ? Wrap(spacing: 8, children: [chance, ?amount])
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [if (hasChance) chance, ?amount],
          );
    final low = Text(
      '${widget.units.degrees(forecast.minTemps[index])}°',
      textAlign: TextAlign.end,
      style: theme.textTheme.bodyLarge?.copyWith(
        color: colors.onSurfaceVariant,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
    final high = Text(
      '${widget.units.degrees(forecast.maxTemps[index])}°',
      textAlign: TextAlign.end,
      style: theme.textTheme.bodyLarge?.copyWith(
        fontWeight: FontWeight.bold,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
    final bar = _TemperatureBar(
      low: forecast.minTemps[index],
      high: forecast.maxTemps[index],
      range: range,
    );
    final temperatures = Semantics(
      label: l10n.highAndLow(
        widget.units.temperature(forecast.maxTemps[index]),
        widget.units.temperature(forecast.minTemps[index]),
      ),
      excludeSemantics: true,
      child: Row(
        mainAxisSize: isLargeText ? MainAxisSize.min : MainAxisSize.max,
        children: [
          if (isLargeText) ...[
            low,
            const SizedBox(width: 10),
            SizedBox(width: 64, child: bar),
            const SizedBox(width: 10),
            high,
          ] else ...[
            // The bars stay in line, also next to "-12°".
            SizedBox(width: scaler.scale(34), child: low),
            const SizedBox(width: 8),
            Expanded(child: bar),
            SizedBox(width: scaler.scale(36), child: high),
          ],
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
      padding: const EdgeInsets.fromLTRB(20, 10, 12, 10),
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
                    children: [icon, rain, temperatures],
                  ),
                ],
              ),
            )
          : Row(
              children: [
                _cell(5, Alignment.centerLeft, nameText),
                const SizedBox(width: 6),
                icon,
                const SizedBox(width: 6),
                _cell(3, Alignment.centerLeft, rain),
                const SizedBox(width: 4),
                Expanded(flex: 9, child: temperatures),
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
  Widget _buildDetails(
    BuildContext context,
    int index,
    ValueListenable<double> seconds,
  ) {
    final l10n = context.l10n;
    final units = widget.units;
    final forecast = widget.forecast;
    final day = forecast.detailsAt(index);
    final chance = forecast.rainChanceAt(index);
    final summary = [
      _describe(
        l10n,
        forecast.weatherCodes[index],
        rainAndSnow: forecast.rainAndSnowAt(index),
      ),
      l10n.highAndLow(
        units.temperature(forecast.maxTemps[index]),
        units.temperature(forecast.minTemps[index]),
      ),
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(summary, style: Theme.of(context).textTheme.bodyMedium),
          ),
          const SizedBox(height: 12),
          if (forecast.partsAt(index) case final parts when parts.isNotEmpty) ...[
            _DayParts(parts, units: units, seconds: seconds),
            const SizedBox(height: 16),
          ],
          WeatherTileGrid(gap: 8, [
            if (forecast.precipitationSumAt(index) case final mm?)
              DayRainTile(mm: mm, chance: chance, units: units),
            if (day.windSpeed case final wind?)
              WindTile(
                speed: wind,
                gust: day.windGust,
                direction: day.windDirection,
                units: units,
                isInset: true,
              ),
            if (day.uvIndex case final uvIndex?)
              UvTile(uvIndex: uvIndex, isInset: true),
            if (day.humidity case final humidity?)
              HumidityTile(humidity: humidity, isInset: true),
          ]),
          if (day.sunPath case final path?) ...[
            const SizedBox(height: 8),
            SunTile(path: path, utcOffset: widget.utcOffset, isInset: true),
          ],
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

/// Such as `Moderate rain · Light snow` when it changes in the day.
String _describe(
  AppLocalizations l10n,
  int code, {
  required (int, int)? rainAndSnow,
}) => [
  for (final code in switch (rainAndSnow) {
    (final first, final second) => [first, second],
    null => [code],
  })
    WeatherUtils.getWeatherDescription(l10n, code),
].join(' · ');

/// The weather in the night, morning, afternoon and evening, side by side.
class _DayParts extends StatelessWidget {
  const _DayParts(this.parts, {required this.units, required this.seconds});

  final List<DayPart> parts;
  final WeatherUnits units;
  final ValueListenable<double> seconds;

  @override
  Widget build(BuildContext context) {
    // Large text needs the width: two next to each other.
    final isLargeText = MediaQuery.textScalerOf(context).scale(10) > 13;
    final columns = isLargeText ? 2 : DayPartName.values.length;
    return Column(
      spacing: 16,
      children: [
        for (var first = 0; first < parts.length; first += columns)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, part)
                    in parts.skip(first).take(columns).indexed) ...[
                  if (i > 0) const VerticalDivider(width: 1),
                  Expanded(child: _buildPart(context, part)),
                ],
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildPart(BuildContext context, DayPart part) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final name = switch (part.name) {
      DayPartName.night => l10n.dayPartNight,
      DayPartName.morning => l10n.dayPartMorning,
      DayPartName.afternoon => l10n.dayPartAfternoon,
      DayPartName.evening => l10n.dayPartEvening,
    };
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Column(
          children: [
            // A long name, such as "Nachmittag", on a narrow phone.
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(name, style: theme.textTheme.bodyMedium),
            ),
            const SizedBox(height: 10),
            WeatherGlyph(
              part.weatherCode,
              rainAndSnow: part.rainAndSnow,
              isDay: part.isDay,
              seconds: seconds,
              // Or the same rain falls in every part.
              ahead: part.name.index * 7.3,
              size: 32,
              semanticLabel: _describe(
                l10n,
                part.weatherCode,
                rainAndSnow: part.rainAndSnow,
              ),
            ),
            const SizedBox(height: 2),
            _RainChance(part.rainChance),
            const SizedBox(height: 6),
            Text(
              '${units.degrees(part.temperature)}°',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            if (part.feelsLike case final feelsLike?)
              Text(
                l10n.feelsLike(units.degrees(feelsLike)),
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// From the lowest to the highest temperature of a day, on the [range] of all
/// days: which day is the warmest shows at a glance.
class _TemperatureBar extends StatelessWidget {
  const _TemperatureBar({
    required this.low,
    required this.high,
    required this.range,
  });

  final double low;
  final double high;
  final (double, double) range;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: const Size(double.infinity, 6),
    painter: _TemperatureBarPainter(
      this,
      track: Theme.of(context).colorScheme.surfaceContainer,
    ),
  );
}

class _TemperatureBarPainter extends CustomPainter {
  const _TemperatureBarPainter(this.bar, {required this.track});

  final _TemperatureBar bar;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    final radius = Radius.circular(size.height / 2);
    final (from, to) = bar.range;
    final span = math.max(to - from, 1);
    double x(double t) => (t - from) / span * (size.width - size.height);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, radius),
      Paint()..color = track,
    );
    final day = Rect.fromLTRB(
      x(bar.low),
      0,
      x(bar.high) + size.height,
      size.height,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(day, radius),
      Paint()
        ..shader = LinearGradient(
          colors: [
            for (var i = 0; i <= 4; i++)
              temperatureColor(bar.low + (bar.high - bar.low) * i / 4),
          ],
        ).createShader(day),
    );
  }

  @override
  bool shouldRepaint(_TemperatureBarPainter old) =>
      old.bar.low != bar.low ||
      old.bar.high != bar.high ||
      old.bar.range != bar.range ||
      old.track != track;
}
