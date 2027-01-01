import 'dart:math' as math;

/// How high the sun stands through a day, worked out from only its [sunrise]
/// and [sunset]. The path is the real one: a short winter day is also a low one.
class SunPath {
  const SunPath({required this.sunrise, required this.sunset});

  /// UTC.
  final DateTime sunrise;
  final DateTime sunset;

  static const _day = Duration(hours: 24);

  Duration get daylight => sunset.difference(sunrise);

  /// About the path of a day earlier: it hardly changes from day to day.
  SunPath get dayBefore => SunPath(
    sunrise: sunrise.subtract(_day),
    sunset: sunset.subtract(_day),
  );

  bool isUpAt(DateTime utc) => !utc.isBefore(sunrise) && utc.isBefore(sunset);

  /// Where [utc] is between midnight (0) and midnight (1), by the sun: halfway
  /// is when the sun is at its highest.
  double positionOf(DateTime utc) {
    final noon = sunrise.add(daylight ~/ 2);
    return (utc.difference(noon).inSeconds / _day.inSeconds + 0.5) % 1;
  }

  /// The height of the sun at [position]: 1 at its highest, 0 at the horizon and
  /// negative below it.
  double heightAt(double position) {
    final horizon = math.cos(math.pi * daylight.inSeconds / _day.inSeconds);
    return (math.cos(2 * math.pi * (position - 0.5)) - horizon) / (1 - horizon);
  }

  /// How much of the daylight is over (0 to 1), or `null` in the dark.
  double? progressAt(DateTime utc) => isUpAt(utc)
      ? utc.difference(sunrise).inSeconds / daylight.inSeconds
      : null;
}

/// How far the moon is in its cycle: 0 is new, 0.25 the first quarter, 0.5 full.
/// Right to within half a day, which nobody sees in a drawing.
double moonPhaseAt(DateTime utc) {
  const cycleDays = 29.530588853;
  final newMoon = DateTime.utc(2000, 1, 6, 18, 14);
  return utc.difference(newMoon).inMinutes / 1440 / cycleDays % 1;
}
