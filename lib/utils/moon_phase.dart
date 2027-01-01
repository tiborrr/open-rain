import 'dart:math' as math;

const _cycleDays = 29.530588853;

/// How far the moon is in its cycle: 0 is new, 0.25 the first quarter, 0.5 full.
///
/// It is how far the moon is ahead of the sun in the sky, with the largest terms
/// of Meeus, *Astronomical Algorithms*, chapters 25 and 47. Right to within about
/// a quarter of an hour, so a date is only wrong right at midnight.
double moonPhaseAt(DateTime utc) {
  final days =
      utc.difference(DateTime.utc(2000, 1, 1, 12)).inSeconds /
      Duration.secondsPerDay;
  double angle(double start, double perDay) =>
      (start + perDay * days) % 360 * math.pi / 180;
  // The moon ahead of the sun on average, both in their own orbits, and the
  // moon from where its orbit crosses that of the sun.
  final d = angle(297.8502, 12.19074912);
  final sun = angle(357.5291, 0.98560028);
  final moon = angle(134.9634, 13.06499295);
  final f = angle(93.2721, 13.22935024);

  var ahead = d * 180 / math.pi;
  for (final (size, at) in [
    (6.2888, moon),
    (1.2740, 2 * d - moon),
    (0.6583, 2 * d),
    (0.2136, 2 * moon),
    (-0.1851, sun),
    (-0.1143, 2 * f),
    (0.0588, 2 * d - 2 * moon),
    (0.0571, 2 * d - sun - moon),
    (0.0533, 2 * d + moon),
    (0.0458, 2 * d - sun),
    (-0.0409, sun - moon),
    (-0.0347, d),
    (-0.0304, sun + moon),
    // How far the sun is ahead of its own average.
    (-1.9146, sun),
    (-0.0200, 2 * sun),
  ]) {
    ahead += size * math.sin(at);
  }
  // Light from the sun is 20 arc seconds behind.
  return (ahead + 0.0057) / 360 % 1;
}

/// How much of the moon is lit at [phase], from 0 to 1.
double moonLitShare(double phase) => 0.5 - 0.5 * math.cos(2 * math.pi * phase);

/// The first time from [utc] on that the moon is at [phase].
DateTime nextMoonPhase(DateTime utc, double phase) {
  DateTime after(DateTime time, double cycles) => time.add(
    Duration(seconds: (cycles * _cycleDays * Duration.secondsPerDay).round()),
  );
  var time = after(utc, (phase - moonPhaseAt(utc)) % 1);
  // The moon is not equally fast everywhere, so go back or on by what is left.
  for (var i = 0; i < 6; i++) {
    time = after(time, (phase - moonPhaseAt(time) + 0.5) % 1 - 0.5);
  }
  return time;
}

enum MoonMoment { newMoon, half, full }

/// The next new, half and full moon, soonest first. The one of today stays for
/// the whole day at the place.
List<({MoonMoment moment, double phase, DateTime localDate})> comingMoons(
  DateTime nowUtc,
  Duration utcOffset,
) {
  final local = nowUtc.toUtc().add(utcOffset);
  final midnight = DateTime.utc(
    local.year,
    local.month,
    local.day,
  ).subtract(utcOffset);
  final moons = [
    for (final (moment, phase) in const [
      (MoonMoment.newMoon, 0.0),
      (MoonMoment.half, 0.25),
      (MoonMoment.full, 0.5),
      (MoonMoment.half, 0.75),
    ])
      (
        moment: moment,
        phase: phase,
        localDate: nextMoonPhase(midnight, phase).add(utcOffset),
      ),
  ]..sort((a, b) => a.localDate.compareTo(b.localDate));
  // Only the first of the two halves.
  final seen = <MoonMoment>{};
  return [
    for (final moon in moons)
      if (seen.add(moon.moment)) moon,
  ];
}
