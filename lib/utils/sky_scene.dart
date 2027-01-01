import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import '../domain/models/radar_fusion.dart';
import '../domain/models/rain_outlook.dart';
import '../domain/models/weather_models.dart';
import 'moon_phase.dart';
import 'rain_intensity_scale.dart';
import 'sun_path.dart';

enum SkyCover { clear, partly, overcast, fog }

enum SkyLight { day, twilight, night }

/// What the sky looks like at a place and time, for the picture behind the
/// headline.
@immutable
class SkyScene {
  const SkyScene({
    required this.light,
    this.cover,
    this.falling,
    this.hasOnlyDrops = false,
    this.intensity = RainIntensity.light,
    this.hasThunder = false,
    this.isFreezing = false,
    this.sunProgress = 0.5,
    this.moonPhase = 0.5,
    this.isSouthern = false,
    this.windAcross = 0,
  });

  /// The picture never says something else than the headline: it rains or snows
  /// in it exactly when [outlook] says so, and a few drops are only a few.
  factory SkyScene.from(
    WeatherData weather, {
    required RainOutlook outlook,
    required DateTime nowUtc,
  }) {
    final code = weather.codeNow(nowUtc);
    final isRaining = outlook.kind == RainOutlookKind.rainNow;
    final path = _pathAt(nowUtc, weather.daily.detailsOn(nowUtc).sunPath);
    final isCurrent = weather.currentUntil?.isAfter(nowUtc) ?? true;
    return SkyScene(
      light: _light(path, nowUtc, isDay: weather.current.isDay),
      // Old weather says nothing about the clouds now.
      cover: !isCurrent
          ? null
          : isRaining
          ? SkyCover.overcast
          : switch (code) {
              0 || 1 => SkyCover.clear,
              2 => SkyCover.partly,
              45 || 48 => SkyCover.fog,
              _ => SkyCover.overcast,
            },
      // Not what the headline is about: that can be rain later.
      falling: isCurrent && (isRaining || outlook.hasDropsNow)
          ? weather.typeAt(nowUtc)
          : null,
      hasOnlyDrops: isCurrent && outlook.hasDropsNow,
      intensity: outlook.intensityNow ?? RainIntensity.light,
      hasThunder: isRaining && code >= 95,
      // As the card shows it: 0° is freezing.
      isFreezing: isCurrent && weather.current.temperature.round() <= 0,
      sunProgress: path?.progressAt(nowUtc) ?? 0.5,
      moonPhase: moonPhaseAt(nowUtc),
      isSouthern: weather.current.lat < 0,
      windAcross: _windAcross(weather.current),
    );
  }

  static double _windAcross(CurrentWeather current) {
    final from = current.windDirection;
    if (from == null) return 0;
    // Looking north: wind from the west blows to the right.
    return -math.sin(from.index * math.pi / 4) *
        (current.windSpeed ?? current.windGust);
  }

  static const _twilight = Duration(minutes: 40);

  /// Far north the sun sets after midnight: then it is still on the path of the
  /// day before.
  static SunPath? _pathAt(DateTime now, SunPath? today) {
    final before = today?.dayBefore;
    return before != null && now.isBefore(before.sunset.add(_twilight))
        ? before
        : today;
  }

  static SkyLight _light(SunPath? path, DateTime now, {required bool isDay}) {
    if (path == null) return isDay ? SkyLight.day : SkyLight.night;
    bool isNear(DateTime time) => now.difference(time).abs() < _twilight;
    if (isNear(path.sunrise) || isNear(path.sunset)) return SkyLight.twilight;
    return path.isUpAt(now) ? SkyLight.day : SkyLight.night;
  }

  final SkyLight light;

  /// `null` when unknown.
  final SkyCover? cover;

  /// What falls right now, or `null` when it is dry.
  final PrecipitationType? falling;

  /// Too little of [falling] to call it rain or snow.
  final bool hasOnlyDrops;
  final RainIntensity intensity;
  final bool hasThunder;

  /// It is 0 °C or colder.
  final bool isFreezing;

  /// From sunrise (0) to sunset (1).
  final double sunProgress;

  /// See [moonPhaseAt].
  final double moonPhase;

  /// There the moon is lit from the other side.
  final bool isSouthern;

  /// How fast the wind blows from left to right in km/h; negative the other way.
  final double windAcross;

  /// How far the wind takes what falls to the side, for each pixel down.
  double get slant => (windAcross / 70).clamp(-0.75, 0.75);

  /// From the top of the sky down. Dark enough for white text, all of them.
  List<Color> get colors {
    final isGrey = cover == SkyCover.overcast || cover == SkyCover.fog;
    return switch (light) {
      // Darker than under clouds: the fog itself is light, also behind the text.
      SkyLight.day when cover == SkyCover.fog => const [
        Color(0xFF38506C),
        Color(0xFF445972),
      ],
      SkyLight.day when isGrey => const [Color(0xFF3B536F), Color(0xFF546B82)],
      SkyLight.day => const [Color(0xFF12539F), Color(0xFF2A6DB4)],
      SkyLight.twilight when isGrey => const [
        Color(0xFF353F5E),
        Color(0xFF755766),
      ],
      SkyLight.twilight => const [
        Color(0xFF2B3A78),
        Color(0xFF74467F),
        Color(0xFFA64D3C),
      ],
      SkyLight.night when isGrey => const [
        Color(0xFF172132),
        Color(0xFF33435A),
      ],
      SkyLight.night => const [Color(0xFF0A1433), Color(0xFF263D74)],
    };
  }

  @override
  bool operator ==(Object other) =>
      other is SkyScene &&
      other.light == light &&
      other.cover == cover &&
      other.falling == falling &&
      other.hasOnlyDrops == hasOnlyDrops &&
      other.intensity == intensity &&
      other.hasThunder == hasThunder &&
      other.isFreezing == isFreezing &&
      other.sunProgress == sunProgress &&
      other.moonPhase == moonPhase &&
      other.isSouthern == isSouthern &&
      other.windAcross == windAcross;

  @override
  int get hashCode => Object.hash(
    light,
    cover,
    falling,
    hasOnlyDrops,
    intensity,
    hasThunder,
    isFreezing,
    sunProgress,
    moonPhase,
    isSouthern,
    windAcross,
  );
}
