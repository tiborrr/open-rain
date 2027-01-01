import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_weather/utils/moon_phase.dart';

void main() {
  test('the moon is new and full when the almanac says so', () {
    for (final (phase, time) in [
      // The solar eclipse of 12 August 2026, and the lunar one of 28 August.
      (0.0, DateTime.utc(2026, 8, 12, 17, 37)),
      (0.5, DateTime.utc(2026, 8, 28, 4, 18)),
      // The first new and full moon of Meeus' century, and both of January 2027.
      (0.0, DateTime.utc(2000, 1, 6, 18, 14)),
      (0.5, DateTime.utc(2000, 1, 21, 4, 40)),
      (0.0, DateTime.utc(2027, 1, 7, 20, 24)),
      (0.5, DateTime.utc(2027, 1, 22, 12, 17)),
    ]) {
      final found = nextMoonPhase(
        time.subtract(const Duration(days: 9)),
        phase,
      );
      expect(
        found.difference(time).inMinutes.abs(),
        lessThan(20),
        reason: '$time, found $found',
      );
    }
  });

  test('the lit part goes from nothing to all of it', () {
    expect(moonLitShare(0), 0);
    expect(moonLitShare(0.25), closeTo(0.5, 1e-9));
    expect(moonLitShare(0.5), 1);
  });

  test('always the next new, half and full moon, from today on', () {
    const offset = Duration(hours: 1);
    for (var hour = 0; hour < 24 * 400; hour += 5) {
      final now = DateTime.utc(2027).add(Duration(hours: hour));
      final local = now.add(offset);
      final today = DateTime.utc(local.year, local.month, local.day);
      final moons = comingMoons(now, offset);
      expect(moons.map((m) => m.moment).toSet(), MoonMoment.values.toSet());
      expect(moons, hasLength(3));
      var before = today;
      for (final moon in moons) {
        expect(moon.localDate.isBefore(before), isFalse, reason: '$now');
        before = moon.localDate;
      }
      expect(before.difference(today).inDays, lessThanOrEqualTo(30));
    }
  });

  test('a full moon stays the next one until the day at the place is over', () {
    // Full at 12:17 UTC on 22 January 2027.
    DateTime fullAt(DateTime now, Duration offset) => comingMoons(
      now,
      offset,
    ).firstWhere((m) => m.moment == MoonMoment.full).localDate;

    const utrecht = Duration(hours: 1);
    expect(fullAt(DateTime.utc(2027, 1, 22, 22, 50), utrecht).day, 22);
    expect(fullAt(DateTime.utc(2027, 1, 22, 23, 10), utrecht).month, 2);
    // In Auckland it is already the 23rd.
    expect(
      fullAt(DateTime.utc(2027, 1, 20), const Duration(hours: 13)).day,
      23,
    );
  });
}
