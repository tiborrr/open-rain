import 'dart:ui' show Brightness;

import '../domain/models/weather_models.dart';
import '../l10n/l10n.dart';
import '../utils/clock_format.dart';
import '../utils/radar_palette.dart';
import '../utils/rain_intensity_scale.dart';
import '../utils/rain_outlook_text.dart';
import '../utils/weather_units.dart';

/// What the home screen widget shows, now and until the forecast ends.
///
/// The system updates a widget only now and then, so this holds a text for
/// every moment it changes: "Light rain from 15:10" becomes "Light rain now" by
/// itself. The native side (`RainWidgetProvider.kt`) only picks the text for the
/// current time and draws it; it has no rules of its own.
Map<String, Object?> rainWidgetContent({
  required AppLocalizations l10n,
  required ClockFormat clock,
  required WeatherUnits units,
  required WeatherData weather,
  required String? placeName,
  required DateTime nowUtc,
}) {
  final minutely = weather.minutely;
  final step = minutely.step;
  String formatTime(DateTime utc) =>
      clock.at(utc, utcOffset: weather.utcOffset, nowUtc: nowUtc);

  final currentUntil = weather.currentUntil;
  final moments = [
    nowUtc,
    if (currentUntil != null && currentUntil.isAfter(nowUtc)) currentUntil,
    for (final time in minutely.times)
      if (time.isAfter(nowUtc)) time,
    // From here on the forecast says nothing.
    if (minutely.times.lastOrNull?.add(step) case final end?
        when end.isAfter(nowUtc))
      end,
  ]..sort();
  final texts = <Map<String, Object?>>[];
  for (final moment in moments) {
    final text = RainOutlookText.of(l10n, clock, weather, nowUtc: moment);
    final last = texts.lastOrNull;
    final kind = text.outlook.kind.name;
    final isSnow = text.type == PrecipitationType.snow;
    // As in the app: old weather says nothing about the temperature now.
    final hasTemperature = currentUntil?.isAfter(moment) ?? true;
    final temperature = hasTemperature
        ? '${units.degrees(weather.current.temperature)}°'
        : '';
    if (last?['title'] == text.title &&
        last?['detail'] == text.brief &&
        last?['kind'] == kind &&
        last?['isSnow'] == isSnow &&
        last?['temperature'] == temperature) {
      continue;
    }
    texts.add({
      'from': moment.millisecondsSinceEpoch,
      'kind': kind,
      'isSnow': isSnow,
      'title': text.title,
      'detail': text.brief,
      'temperature': temperature,
      // For screen readers.
      'temperatureLabel': hasTemperature
          ? units.temperature(weather.current.temperature)
          : '',
    });
  }

  final ahead = [
    for (final (i, time) in minutely.times.indexed)
      if (time.add(step).isAfter(nowUtc)) i,
  ];
  final peak = ahead.fold<double>(
    0,
    (peak, i) =>
        minutely.precipitation[i] > peak ? minutely.precipitation[i] : peak,
  );
  final top = RainIntensityScale.maxChartY(peak);
  // The widget's texts are white, as on the dark map.
  final palette = RadarPalette.of(Brightness.dark);
  final updated = minutely.issuedAt ?? weather.updatedAt;
  return {
    'place': placeName ?? l10n.currentLocation,
    'updated': updated == null ? '' : formatTime(updated),
    'texts': texts,
    'stepMs': step.inMilliseconds,
    // How high the chart is at each step, from 0 to 1. What is less than a few
    // drops is dry, as in the texts. Kept as 'bars' for existing widget data.
    'bars': [
      for (final i in ahead)
        {
          'at': minutely.times[i].millisecondsSinceEpoch,
          'height': minutely.precipitation[i] < RainIntensity.dropsMinMmPerHour
              ? 0
              : (RainIntensityScale.toChartY(minutely.precipitation[i]) / top)
                    .clamp(0.0, 1.0),
        },
    ],
    // Intensity reference lines (Light / Moderate / Heavy) that fit below the
    // chart top, on the same 0..1 scale as 'bars'.
    'levels': [
      for (final level in RainIntensity.values)
        if (RainIntensityScale.toChartY(level.minMmPerHour) case final y
            when y < top)
          {
            'height': y / top,
            'label': switch (level) {
              RainIntensity.light => l10n.rainLight,
              RainIntensity.moderate => l10n.rainModerate,
              RainIntensity.heavy => l10n.rainHeavy,
            },
            'color': palette.colorOf(level.minMmPerHour).toARGB32(),
          },
    ],
    // The map's colours below the rain line, each from the height of the amount
    // it starts at. The first starts at the baseline, so no gap is left there.
    'colors': [
      for (final (i, (from, color)) in palette.legend.indexed)
        if (i == 0 ? 0.0 : RainIntensityScale.toChartY(from) / top
            case final height when height < 1)
          {'height': height, 'color': color.toARGB32()},
    ],
    'hours': [
      for (final i in ahead)
        if (minutely.times[i].add(weather.utcOffset).minute % 30 == 0)
          {
            'at': minutely.times[i].millisecondsSinceEpoch,
            'label': clock.time(
              minutely.times[i].toUtc().add(weather.utcOffset),
            ),
          },
    ],
  };
}

/// When the widget shows another text than before.
List<DateTime> rainWidgetChanges(Map<String, Object?> content) => [
  for (final text in (content['texts']! as List).cast<Map<String, Object?>>())
    DateTime.fromMillisecondsSinceEpoch(text['from']! as int, isUtc: true),
];
