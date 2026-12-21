import 'dart:math' as math;

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/l10n.dart';
import '../models/weather_models.dart';
import '../theme.dart';
import '../utils/weather_utils.dart';
import 'section_header.dart';

class HourlyForecastList extends StatelessWidget {
  final HourlyForecast forecast;
  final Duration utcOffset;
  final DateTime localNow;

  const HourlyForecastList({
    super.key,
    required this.forecast,
    required this.utcOffset,
    required this.localNow,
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
    final startIndex = forecast.times.indexWhere((t) {
      final localT = t.add(utcOffset);
      return localT.isAtSameMomentAs(nowHour) || localT.isAfter(nowHour);
    });

    final actualStartIndex = startIndex < 0 ? 0 : startIndex;
    final remainingItems = forecast.times.length - actualStartIndex;
    final length = remainingItems > 24 ? 24 : remainingItems;

    final textScaler = MediaQuery.textScalerOf(context);
    final cardHeight = textScaler.scale(120.0).clamp(120.0, 160.0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(context.l10n.next24Hours),
        const SizedBox(height: 16),
        // One card around the strip, like the 14-day outlook. Separate tinted
        // tiles per hour looked like buttons.
        Container(
          height: cardHeight + 24,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(AppTheme.borderRadius),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.03),
                blurRadius: 20,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            itemCount: length,
            separatorBuilder: (context, index) => const SizedBox(width: 4),
            itemBuilder: (context, index) {
              final forecastIndex = actualStartIndex + index;
              final time = forecast.times[forecastIndex].add(utcOffset);
              final isNow = time.isAtSameMomentAs(nowHour);
              final hour = isNow
                  ? context.l10n.hourlyNow
                  : '${time.hour.toString().padLeft(2, '0')}:00';
              final code = forecast.weatherCodes[forecastIndex];

              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      hour,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontWeight: isNow ? FontWeight.bold : null,
                      ),
                    ),
                    Icon(
                      WeatherUtils.getWeatherIcon(code),
                      color: WeatherUtils.getWeatherColor(code),
                      semanticLabel: WeatherUtils.getWeatherDescription(
                        context.l10n,
                        code,
                      ),
                    ),
                    Text(
                      '${forecast.temperatures[forecastIndex].toStringAsFixed(0)}°',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class DailyForecastList extends StatefulWidget {
  final DailyForecast forecast;
  final Duration utcOffset;

  const DailyForecastList({
    super.key,
    required this.forecast,
    required this.utcOffset,
  });

  @override
  State<DailyForecastList> createState() => _DailyForecastListState();
}

class _DailyForecastListState extends State<DailyForecastList> {
  bool _isExpanded = false;

  String _formatDate(AppLocalizations l10n, DateTime date, DateTime localNow) {
    final diff = DateTime(date.year, date.month, date.day)
        .difference(DateTime(localNow.year, localNow.month, localNow.day))
        .inDays;

    return switch (diff) {
      0 => l10n.today,
      1 => l10n.tomorrow,
      _ => DateFormat.E(l10n.localeName).addPattern('d').format(date),
    };
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final localNow = DateTime.now().toUtc().add(widget.utcOffset);
    final total = widget.forecast.times.length;
    const collapsedCount = 5;
    final displayedCount =
        _isExpanded ? total : math.min(collapsedCount, total);
    final hiddenCount = total - collapsedCount;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(l10n.dailyOutlookHeading),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(AppTheme.borderRadius),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.03),
                blurRadius: 20,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: displayedCount,
            separatorBuilder: (context, index) => const Divider(height: 32, thickness: 0.5, color: Colors.black12),
            itemBuilder: (context, index) {
              final date = widget.forecast.times[index].add(widget.utcOffset);
              final dateStr = _formatDate(l10n, date, localNow);
              
              return Row(
                children: [
                  SizedBox(
                    width: 75,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        dateStr,
                        style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: Theme.of(context).colorScheme.onSurface,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    WeatherUtils.getWeatherIcon(widget.forecast.weatherCodes[index]),
                    color: WeatherUtils.getWeatherColor(widget.forecast.weatherCodes[index]),
                    size: 24,
                    semanticLabel: WeatherUtils.getWeatherDescription(
                      l10n,
                      widget.forecast.weatherCodes[index],
                    ),
                  ),
                  const Spacer(),
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '${widget.forecast.maxTemps[index].toStringAsFixed(0)}°',
                            style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                                  fontWeight: FontWeight.bold,
                                  color: Theme.of(context).colorScheme.onSurface,
                                ),
                          ),
                          const SizedBox(width: 12),
                          Text(
                            '${widget.forecast.minTemps[index].toStringAsFixed(0)}°',
                            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: Theme.of(context).colorScheme.onSurfaceVariant.withValues(alpha: 0.5),
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        if (hiddenCount > 0) ...[
        const SizedBox(height: 8),
        Center(
          child: TextButton.icon(
            onPressed: () {
              setState(() {
                _isExpanded = !_isExpanded;
              });
            },
            icon: Icon(
              _isExpanded ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down, 
              size: 20,
            ),
            label: Text(
              _isExpanded
                  ? l10n.showLess
                  : l10n.showRemainingDays(hiddenCount),
            ),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.primary,
            ),
          ),
        ),
        ],
      ],
    );
  }
}
