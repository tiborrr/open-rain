import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import '../domain/models/weather_models.dart';

/// A drop or a flake below the cloud of a weather icon, on its grid of 24 by 24.
@immutable
class FallingParticle {
  const FallingParticle({
    required this.at,
    required this.radius,
    this.length = 0,
    this.opacity = 1,
  });

  /// The head of a drop, the middle of a flake.
  final Offset at;

  /// Half its width.
  final double radius;

  /// From the head of a drop back to its tail; 0 for a flake.
  final double length;
  final double opacity;

  bool get isSnow => length == 0;
}

/// What falls in a weather icon. Everything has its own lane, wider than itself,
/// and the lanes go down side by side: so nothing ever touches. Within its lane
/// each is free: its size, its place and its speed differ, as in real weather.
abstract final class FallingLanes {
  FallingLanes._();

  static const _top = 9.0;
  static const _way = 14.5;
  static const _left = 5.0;
  static const _width = 14.0;

  /// How far a lane goes to the left for each step down.
  static const slant = 0.18;

  /// Where the lightning is: between the lanes.
  static const bolt = Rect.fromLTWH(9.6, 12.4, 4.8, 10.6);

  /// How far each lane is ahead, in parts of the way from one particle to the
  /// next. In no order, so that they do not fall in rows.
  static const _ahead = [0.0, 0.45, 0.15, 0.7, 0.3, 0.85];

  /// How long each lane takes, compared to the others.
  static const _pace = [1.0, 1.22, 0.9, 1.12, 0.94, 1.28];

  static const _rainSeconds = 0.8;
  static const _snowSeconds = 3.6;

  /// How long rain takes to turn into snow and back.
  static const _changeSeconds = 7.5;

  /// The particles at [time] for the weather [code]. With [other], the snow or
  /// rain of the same day, one changes into the other and back. There is always
  /// some of both: one look has to be enough.
  static List<FallingParticle> at(double time, int code, {int? other}) {
    if (other == null) {
      return _isSnow(code) ? _snow(time, code) : _rain(time, code);
    }
    const lanes = 6;
    return [
      for (var lane = 0; lane < lanes; lane++)
        ..._mixed(time, lane, lanes, [code, other][lane % 2], lane.isEven),
    ];
  }

  static bool _isSnow(int code) =>
      PrecipitationType.ofCode(code) == PrecipitationType.snow;

  /// Rain and snow take turns from lane to lane. Of the three lanes that each
  /// has, one to three are in use.
  static Iterable<FallingParticle> _mixed(
    double time,
    int lane,
    int lanes,
    int code,
    bool isFirst,
  ) {
    double opacity(double start) {
      final change = math.sin(start * 2 * math.pi / _changeSeconds);
      final used = 2 + (isFirst ? change : -change);
      // The middle one stays.
      final turn = const [1, 0, 2][lane ~/ 2];
      return (used - turn).clamp(0.0, 1.0);
    }

    return _isSnow(code)
        ? _lane(
            time,
            lane,
            lanes,
            count: 2,
            seconds: _snowSeconds,
            radius: 1.15,
            opacity: opacity,
          )
        : _lane(
            time,
            lane,
            lanes,
            count: 2,
            seconds: _rainSeconds,
            radius: 0.8,
            length: 5,
            opacity: opacity,
          );
  }

  static List<FallingParticle> _rain(double time, int code) {
    final (lanes, count, length) = switch (code) {
      51 || 53 || 61 || 80 => (4, 1, 4.8),
      55 || 63 || 81 => (5, 2, 5.0),
      _ => (6, 2, 5.8),
    };
    final isThunder = code >= 95;
    return [
      for (var lane = 0; lane < lanes; lane++)
        // The two in the middle make room for the lightning.
        if (!isThunder || lane < 2 || lane > 3)
          ..._lane(
            time,
            lane,
            lanes,
            count: count,
            seconds: count == 1 ? _rainSeconds : _rainSeconds * 1.15,
            radius: 1,
            length: length,
            isOutside: isThunder,
          ),
    ];
  }

  static List<FallingParticle> _snow(double time, int code) {
    final (lanes, count, radius) = switch (code) {
      71 || 77 || 85 => (4, 2, 1.45),
      73 => (4, 3, 1.45),
      _ => (5, 3, 1.15),
    };
    return [
      for (var lane = 0; lane < lanes; lane++)
        ..._lane(
          time,
          lane,
          lanes,
          count: count,
          seconds: _snowSeconds,
          radius: radius,
        ),
    ];
  }

  /// [count] particles that follow each other down one lane. [radius] and
  /// [length] are those of the largest. With [isOutside] they keep to the side of
  /// the lane that is away from the middle of the icon.
  static Iterable<FallingParticle> _lane(
    double time,
    int lane,
    int lanes, {
    required int count,
    required double seconds,
    required double radius,
    double length = 0,
    bool isOutside = false,
    double Function(double start)? opacity,
  }) sync* {
    final middle = _left + _width * (lane + 0.5) / lanes;
    final way = seconds * _pace[lane];
    for (var i = 0; i < count; i++) {
      // Where there are many, they can follow each other less evenly.
      final late = count < 3 ? 0.0 : 0.35 * _chance(lane, i, 0, 4);
      final falls = time / way + (i + _ahead[lane] + late) / count;
      final part = falls % 1;
      final shown = opacity?.call(time - part * way) ?? 1.0;
      if (shown == 0) continue;
      // Another one each time.
      double chance(int what) => _chance(lane, i, falls.floor(), what);
      final size = radius * (0.7 + 0.3 * chance(0));
      // What the lane leaves free beside it.
      final room = _width / lanes / 2 - size * 1.03;
      final aside = !isOutside
          ? 2 * chance(1) - 1
          : lane < lanes / 2
          ? -chance(1)
          : chance(1);
      yield FallingParticle(
        at: Offset(
          middle -
              slant * _way * (part - 0.5) +
              room *
                  (length > 0
                      ? aside
                      : 0.4 * aside +
                            0.6 * math.sin(time * 1.5 + 6.3 * chance(2))),
          _top + _way * part,
        ),
        radius: size,
        length: length * (0.65 + 0.35 * chance(3)),
        // Gone before the edge of the icon.
        opacity: shown * ((1 - part) / 0.22).clamp(0.0, 1.0),
      );
    }
  }

  /// From 0 to 1, and always the same for the same drop.
  static double _chance(int lane, int i, int fall, int what) {
    final wave =
        math.sin(lane * 12.99 + i * 78.23 + fall * 37.72 + what * 4.58) *
        43758.55;
    return wave - wave.floorToDouble();
  }
}
