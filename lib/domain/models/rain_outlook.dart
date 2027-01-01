import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../utils/rain_intensity_scale.dart';
import 'weather_models.dart';

enum RainOutlookKind {
  /// The forecast does not cover the coming minutes. Never read this as dry.
  unknown,
  dry,

  /// Too little to call rain, see [RainIntensity.dropsMinMmPerHour].
  drops,
  rainLater,
  rainNow,
}

/// The answer to "will I get wet, and when?", from the rain series at a place.
///
/// Only the part of the series that is still ahead counts, so an old forecast
/// gives [RainOutlookKind.unknown] instead of a false "dry".
@immutable
class RainOutlook {
  const RainOutlook._({
    required this.kind,
    this.start,
    this.end,
    this.horizon,
    this.intensity,
    this.intensityNow,
    this.peakAt,
    this.next,
    this.dropsStart,
    this.hasDropsNow = false,
    this.hasDropsAfter = false,
  });

  static const RainOutlook unknown = RainOutlook._(
    kind: RainOutlookKind.unknown,
  );

  /// Showers this close together count as one: a few dry minutes are no
  /// reason to put the umbrella away.
  static const Duration _shortBreak = Duration(minutes: 10);

  final RainOutlookKind kind;

  /// When the rain or the drops start (UTC).
  final DateTime? start;

  /// When the rain stops (UTC), or `null` when it lasts to the [horizon].
  final DateTime? end;

  /// Until when the series says anything (UTC).
  final DateTime? horizon;

  /// The heaviest rain in the coming shower.
  final RainIntensity? intensity;

  /// How hard it rains now, for [RainOutlookKind.rainNow].
  final RainIntensity? intensityNow;

  /// When the shower first reaches [intensity] (UTC).
  final DateTime? peakAt;

  /// The shower after [end], if any. Its times are like [start] and [end].
  final ({DateTime start, DateTime? end, RainIntensity intensity})? next;

  /// When a few drops start to fall (UTC), well before the rain at [start].
  final DateTime? dropsStart;

  /// Whether a few drops fall right now, and no rain.
  final bool hasDropsNow;

  /// Whether it stays a little wet after [end], until [next] or the [horizon].
  final bool hasDropsAfter;

  /// The shower that starts at step [first] of [ahead]: its last wet step and
  /// heaviest rain (mm/h). It goes on over breaks of up to [_shortBreak].
  static ({int last, double peak}) _shower(
    MinutelyForecast forecast,
    List<int> ahead,
    int first,
    bool Function(int) isWet,
  ) {
    var last = first;
    var peak = forecast.precipitation[first];
    for (final i in ahead.where((i) => i > first && isWet(i))) {
      final dry = forecast.times[i].difference(
        forecast.times[last].add(forecast.step),
      );
      if (dry > _shortBreak) break;
      last = i;
      peak = math.max(peak, forecast.precipitation[i]);
    }
    return (last: last, peak: peak);
  }

  factory RainOutlook.from(MinutelyForecast forecast, DateTime nowUtc) {
    final step = forecast.step;
    final ahead = [
      for (var i = 0; i < forecast.times.length; i++)
        if (forecast.times[i].add(step).isAfter(nowUtc)) i,
    ];
    if (ahead.isEmpty ||
        forecast.times[ahead.first].isAfter(nowUtc.add(step))) {
      return unknown;
    }
    final horizon = forecast.times[ahead.last].add(step);

    bool isWet(int i) =>
        RainIntensity.isRain(forecast.precipitation[i]);
    bool hasDrops(int i) =>
        forecast.precipitation[i] >= RainIntensity.dropsMinMmPerHour;
    final hasDropsNow =
        !forecast.times[ahead.first].isAfter(nowUtc) &&
        hasDrops(ahead.first) &&
        !isWet(ahead.first);
    final first = ahead.where(isWet).firstOrNull;
    if (first == null) {
      final drops = ahead.where(hasDrops).firstOrNull;
      return RainOutlook._(
        kind: drops == null ? RainOutlookKind.dry : RainOutlookKind.drops,
        start: drops == null ? null : forecast.times[drops],
        horizon: horizon,
        hasDropsNow: hasDropsNow,
      );
    }

    final (last: lastWet, :peak) = _shower(forecast, ahead, first, isWet);
    final nextWet = ahead.where((i) => i > lastWet && isWet(i)).firstOrNull;
    final next = nextWet == null
        ? null
        : _shower(forecast, ahead, nextWet, isWet);
    final nextEnd = next == null ? null : forecast.times[next.last].add(step);

    final after = ahead
        .where((i) => i > lastWet && (nextWet == null || i < nextWet))
        .toList();
    final start = forecast.times[first];
    // A short tail of drops belongs to the rain; a long one the user should
    // know about.
    final hasLongTail =
        nextWet == null && step * after.where(hasDrops).length > _shortBreak;
    final tail = nextWet == null && !hasLongTail
        ? after.takeWhile(hasDrops).lastOrNull
        : null;
    final end = forecast.times[tail ?? lastWet].add(step);
    // Drops right before the rain are its start.
    final firstDrops = ahead.where((i) => i < first && hasDrops(i)).firstOrNull;
    final dropsStart =
        firstDrops != null &&
            start.difference(forecast.times[firstDrops]) > _shortBreak
        ? forecast.times[firstDrops]
        : null;
    return RainOutlook._(
      kind: start.isAfter(nowUtc)
          ? RainOutlookKind.rainLater
          : RainOutlookKind.rainNow,
      start: start,
      end: end.isBefore(horizon) ? end : null,
      horizon: horizon,
      intensity: RainIntensity.of(peak),
      intensityNow: start.isAfter(nowUtc)
          ? null
          : RainIntensity.of(forecast.precipitation[first]),
      peakAt:
          forecast.times[ahead.firstWhere(
            (i) =>
                i >= first &&
                forecast.precipitation[i] >=
                    math.min(peak, RainIntensity.of(peak).minMmPerHour),
          )],
      next: nextWet == null
          ? null
          : (
              start: forecast.times[nextWet],
              end: nextEnd!.isBefore(horizon) ? nextEnd : null,
              intensity: RainIntensity.of(next!.peak),
            ),
      dropsStart: dropsStart,
      hasDropsNow: hasDropsNow,
      // A break counts as dry when most of it is.
      hasDropsAfter: nextWet == null
          ? hasLongTail
          : after.where(hasDrops).length * 2 >= after.length,
    );
  }
}

/// The next rain in the 24 hours after [afterUtc], for when it is dry until
/// then: the first hour in which it is likely, or else the first with a real
/// chance. An hour that already started counts from [afterUtc].
({DateTime time, int chance})? nextLikelyRain(
  HourlyForecast hourly, {
  required DateTime afterUtc,
}) {
  final until = afterUtc.add(const Duration(hours: 24));
  ({DateTime time, int chance})? possible;
  for (final (i, time) in hourly.times.indexed) {
    if (!time.add(const Duration(hours: 1)).isAfter(afterUtc)) continue;
    if (time.isAfter(until)) break;
    final chance = hourly.rainChanceAt(i) ?? 0;
    if (chance < littleRainChance) continue;
    final hour = (
      time: time.isBefore(afterUtc) ? afterUtc : time,
      chance: chance,
    );
    if (chance >= likelyRainChance) return hour;
    possible ??= hour;
  }
  return possible;
}
