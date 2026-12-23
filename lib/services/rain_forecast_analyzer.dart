import '../domain/models/rain_outlook.dart';
import '../domain/models/weather_models.dart';
import '../l10n/l10n.dart';
import '../utils/clock_format.dart';
import '../utils/precipitation_name.dart';
import '../utils/rain_intensity_scale.dart';

/// Result of [RainForecastAnalyzer.analyze] when rain is expected soon.
///
/// All times are UTC. [untilStart] is the gap between `now` and [startUtc];
/// [duration] is how long the shower that starts at [startUtc] lasts.
class RainForecast {
  const RainForecast({
    required this.startUtc,
    required this.untilStart,
    required this.duration,
    this.placeName,
    this.type = PrecipitationType.rain,
    this.intensity,
    this.isOpenEnded = false,
  });

  /// Whether the rain goes on until the forecast ends, so maybe longer.
  final bool isOpenEnded;

  final PrecipitationType type;

  /// The heaviest it gets.
  final RainIntensity? intensity;

  /// [intensity] as a number, to compare: higher is heavier.
  int get level => intensity?.index ?? 0;

  /// The place the forecast is for, when it has a name.
  final String? placeName;
  final DateTime startUtc;
  final Duration untilStart;
  final Duration duration;

  DateTime get endUtc => startUtc.add(duration);

  @override
  String toString() =>
      'RainForecast(startUtc: $startUtc, untilStart: $untilStart, duration: $duration)';
}

/// Turns the outlook of the app's headline into an alert, when rain starts
/// within [lookahead]. Both use [RainOutlook], so they agree.
abstract final class RainForecastAnalyzer {
  RainForecastAnalyzer._();

  /// How far ahead we look when deciding to fire an alert. The check runs
  /// every 15 minutes, so the alert comes 15 to 30 minutes ahead.
  static const Duration lookahead = Duration(minutes: 30);

  /// Returns a [RainForecast] when an alert should fire, or `null` otherwise.
  ///
  /// [nowUtc] must be in UTC; [MinutelyForecast.times] are also stored in UTC
  /// (see `WeatherData.parseTime`), so the comparisons below are consistent.
  static RainForecast? analyze({
    required MinutelyForecast minutely,
    required DateTime nowUtc,
    String? placeName,
  }) {
    final outlook = RainOutlook.from(minutely, nowUtc);
    final start = outlook.start;
    // Not when it already rains: the user knows.
    if (outlook.kind != RainOutlookKind.rainLater ||
        start == null ||
        start.isAfter(nowUtc.add(lookahead))) {
      return null;
    }
    return RainForecast(
      startUtc: start,
      untilStart: start.difference(nowUtc),
      duration: (outlook.end ?? outlook.horizon!).difference(start),
      placeName: placeName,
      intensity: outlook.intensity,
      isOpenEnded: outlook.end == null,
      type: minutely.typeAt(minutely.times.indexOf(start)),
    );
  }
}

/// Notification title for [forecast], such as "Utrecht: Heavy rain from 14:45".
/// A clock time stays true when the user reads it later.
String rainNotificationTitle(
  AppLocalizations l10n,
  RainForecast forecast, {
  required bool alwaysUse24Hour,
}) {
  final precipitation = precipitationName(
    l10n,
    forecast.intensity,
    type: forecast.type,
  );
  final clock = ClockFormat.forDevice(
    l10n.localeName,
    alwaysUse24Hour: alwaysUse24Hour,
  );
  // On the user's own clock, whatever the place.
  final title = l10n.rainFrom(
    precipitation,
    clock.time(forecast.startUtc.toLocal()),
  );
  final place = forecast.placeName;
  return place == null ? title : '$place: $title';
}

/// Notification text for [forecast]: how long the rain lasts.
String rainNotificationBody(AppLocalizations l10n, RainForecast forecast) {
  final minutes = forecast.duration.inMinutes;
  return [
    if (forecast.type == PrecipitationType.ice) l10n.iceWarning,
    forecast.isOpenEnded ? l10n.lastsAtLeast(minutes) : l10n.lastsAbout(minutes),
  ].join(' ');
}
