import '../l10n/l10n.dart';
import '../models/rain_outlook.dart';
import '../models/weather_models.dart';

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
    this.isSnow = false,
  });

  final bool isSnow;

  /// The place the forecast is for, when it has a name.
  final String? placeName;
  final DateTime startUtc;
  final Duration untilStart;
  final Duration duration;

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
      isSnow: minutely.isSnowAt(minutely.times.indexOf(start)),
    );
  }
}

/// Notification title for [forecast], e.g. "Utrecht: Rain in 10 min".
String rainNotificationTitle(AppLocalizations l10n, RainForecast forecast) {
  final untilMin = forecast.untilStart.inMinutes;
  final title = switch ((untilMin <= 1, forecast.isSnow)) {
    (true, false) => l10n.rainNowTitle,
    (false, false) => l10n.rainSoonTitle(untilMin),
    (true, true) => l10n.snowNowTitle,
    (false, true) => l10n.snowSoonTitle(untilMin),
  };
  final place = forecast.placeName;
  return place == null ? title : '$place: $title';
}

/// Notification text for [forecast]: when the rain starts and how long it
/// lasts.
String rainNotificationBody(AppLocalizations l10n, RainForecast forecast) {
  final untilMin = forecast.untilStart.inMinutes;
  final durMin = forecast.duration.inMinutes;
  return switch ((untilMin <= 1, forecast.isSnow)) {
    (true, false) => l10n.rainNowBody(durMin),
    (false, false) => l10n.rainSoonBody(untilMin, durMin),
    (true, true) => l10n.snowNowBody(durMin),
    (false, true) => l10n.snowSoonBody(untilMin, durMin),
  };
}
