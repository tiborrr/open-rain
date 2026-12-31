import 'dart:math' as math;

import 'package:clock/clock.dart';

import '../../utils/rain_intensity_scale.dart';
import 'weather_models.dart';

/// One answer from two sources: the model's weather, corrected with what the
/// radar sees. Every card of the dashboard reads the weather through this, so
/// they agree.
extension RadarFusion on WeatherData {
  /// What falls at [utc]. The radar does not tell.
  PrecipitationType typeAt(DateTime utc) {
    final hour = hourly.indexAt(utc);
    final isNow = utc.difference(clock.now()).inMinutes < 5;
    final (code, temperature) = isNow || hour == null
        ? (current.weatherCode, current.temperature)
        : (hourly.weatherCodes[hour], hourly.temperatures[hour]);
    if (code < _firstWetCode && _iceCodeAround(hour) != null) {
      return PrecipitationType.ice;
    }
    return code < _firstWetCode && temperature <= _snowMaxC
        ? PrecipitationType.snow
        : PrecipitationType.ofCode(code);
  }

  /// The model's code for freezing rain in [hour], or in the one after or before
  /// when nothing falls in [hour]. The radar can see it a little earlier or later
  /// than the model, and then it is no snow, however cold it is.
  int? _iceCodeAround(int? hour) {
    if (hour == null) return null;
    for (final i in [hour, hour + 1, hour - 1]) {
      final code = hourly.weatherCodes.elementAtOrNull(math.max(i, 0));
      if (code == null || code < _firstWetCode) continue;
      return PrecipitationType.ofCode(code) == PrecipitationType.ice
          ? code
          : null;
    }
    return null;
  }

  /// What falls below this is probably snow, when only the radar sees it.
  static const double _snowMaxC = 0.5;

  /// The weather code for now, made to agree with [minutely] when that comes
  /// from the radar: the model can miss a shower, or see one that is not there.
  int codeNow(DateTime utc) {
    final mmPerHour = minutely.isRadar ? minutely.intensityAt(utc) : null;
    return mmPerHour == null
        ? current.weatherCode
        : _codeWithRadar(
            current.weatherCode,
            mmPerHour,
            current.temperature,
            iceCode: _iceCodeAround(hourly.indexAt(utc)),
          );
  }

  /// [hourly], made to agree with the radar in the hours it covers and with
  /// the headline after that: a small chance of rain is no rain, unless the
  /// chart shows some, and a large chance is.
  HourlyForecast hourlyFrom(DateTime nowUtc) {
    final codes = [...hourly.weatherCodes];
    final chances = [
      for (var i = 0; i < codes.length; i++) hourly.rainChanceAt(i),
    ];
    final amounts = [...hourly.precipitation];
    for (var i = 0; i < codes.length; i++) {
      final code = codes[i];
      if (code >= _firstThunderCode) continue;
      final start = hourly.times[i];
      final end = start.add(const Duration(hours: 1));
      if (!end.isAfter(nowUtc)) continue;
      final from = start.isAfter(nowUtc) ? start : nowUtc;
      var peak = minutely.peakBetween(from, end);
      final isWhole = peak != null;
      final radarEnd = minutely.end;
      if (minutely.isRadar &&
          radarEnd != null &&
          !start.isAfter(radarEnd) &&
          end.isAfter(radarEnd)) {
        // The radar stops in this hour. Rain at its end goes on in this hour;
        // without it the model knows the rest better.
        final lastStep = radarEnd.subtract(minutely.step);
        peak = minutely.peakBetween(
          from.isBefore(lastStep) ? from : lastStep,
          radarEnd,
        );
        if ((peak ?? 0) < RainIntensity.dropsMinMmPerHour) peak = null;
      }
      final isDry = (peak ?? 0) < RainIntensity.dropsMinMmPerHour;
      if (peak != null && minutely.isRadar) {
        codes[i] = _codeWithRadar(
          code,
          peak,
          hourly.temperatures[i],
          iceCode: _iceCodeAround(i),
        );
        // The radar knows better than the model's chance. Only drops on the
        // radar still leave the chance of real rain.
        if (isDry) {
          chances[i] = 0;
        } else if (RainIntensity.isRain(peak)) {
          chances[i] = 100;
        }
        if (isWhole && i < amounts.length) {
          amounts[i] = minutely.amountBetween(from, end);
        }
      } else if (isDry &&
          code >= _firstWetCode &&
          PrecipitationType.ofCode(code) != PrecipitationType.ice &&
          (chances[i] ?? 100) < littleRainChance) {
        codes[i] = _overcastCode;
      } else {
        codes[i] = _codeWithChance(code, chances[i], hourly.temperatures[i]);
      }
    }
    return HourlyForecast(
      times: hourly.times,
      temperatures: hourly.temperatures,
      weatherCodes: codes,
      rainChances: chances,
      precipitation: amounts,
      daylight: hourly.daylight,
    );
  }

  /// [daily], with only the rest of the day in today's weather and rain: a
  /// shower of this morning is no reason to take an umbrella.
  DailyForecast dailyFrom(DateTime nowUtc) {
    final hours = hourlyFrom(nowUtc);
    final daily = _withChances(this.daily).copyWith(
      rainAndSnow: [
        for (final day in this.daily.times) _rainAndSnow(hours, day, nowUtc),
      ],
    );
    final today = daily.times.lastIndexWhere((t) => !t.isAfter(nowUtc));
    if (today < 0) return daily;
    final midnight = daily.times[today].add(const Duration(days: 1));
    final rest = [
      for (final (i, time) in hours.times.indexed)
        if (time.add(const Duration(hours: 1)).isAfter(nowUtc) &&
            time.isBefore(midnight))
          i,
    ];
    if (rest.isEmpty) return daily;
    final hasAmounts = rest.last < hours.precipitation.length;
    return daily.copyWith(
      weatherCodes: [...daily.weatherCodes]
        // The codes go up with how bad the weather is.
        ..[today] = rest.map((i) => hours.weatherCodes[i]).reduce(math.max),
      precipitationSums: [
        for (final (i, sum) in daily.precipitationSums.indexed)
          i == today && hasAmounts
              ? rest.fold<double>(0, (sum, i) => sum + hours.precipitation[i])
              : sum,
      ],
      rainChances: [
        for (final (i, chance) in daily.rainChances.indexed)
          i == today
              ? rest.map((i) => hours.rainChanceAt(i) ?? 0).reduce(math.max)
              : chance,
      ],
    );
  }

  /// The heaviest rain and the heaviest snow in what is left of [day], or `null`
  /// without one of them.
  static (int, int)? _rainAndSnow(
    HourlyForecast hours,
    DateTime day,
    DateTime nowUtc,
  ) {
    final end = day.add(const Duration(days: 1));
    int? rain;
    int? snow;
    var isSnowFirst = false;
    for (final (i, time) in hours.times.indexed) {
      if (time.isBefore(day) || !time.isBefore(end)) continue;
      if (!time.add(const Duration(hours: 1)).isAfter(nowUtc)) continue;
      final code = hours.weatherCodes[i];
      if (code < _firstWetCode) continue;
      switch (PrecipitationType.ofCode(code)) {
        case PrecipitationType.rain:
          rain = math.max(rain ?? 0, code);
        case PrecipitationType.snow:
          isSnowFirst = isSnowFirst || rain == null;
          snow = math.max(snow ?? 0, code);
        case PrecipitationType.ice:
          break;
      }
    }
    if (rain == null || snow == null) return null;
    return isSnowFirst ? (snow, rain) : (rain, snow);
  }

  static const _overcastCode = 3;

  /// Drizzle, and everything after it is wet too.
  static const _firstWetCode = 51;

  /// Thunderstorms, which the radar cannot rule out.
  static const _firstThunderCode = 95;

  static int _codeWithRadar(
    int code,
    double mmPerHour,
    double temperature, {
    required int? iceCode,
  }) {
    if (code >= _firstThunderCode) return code;
    final isWet = code >= _firstWetCode;
    if (mmPerHour < RainIntensity.dropsMinMmPerHour) {
      return isWet ? _overcastCode : code;
    }
    if (!isWet && iceCode != null) return iceCode;
    // Real rain on the radar is more than the model's drizzle.
    final isDrizzle = code == 51 || code == 53 || code == 55;
    if (isWet &&
        !(isDrizzle && RainIntensity.isRain(mmPerHour))) {
      return code;
    }
    final isSnow = temperature <= _snowMaxC;
    if (!RainIntensity.isRain(mmPerHour)) return isSnow ? 71 : 51;
    return switch (RainIntensity.of(mmPerHour)) {
      RainIntensity.light => isSnow ? 71 : 61,
      RainIntensity.moderate => isSnow ? 73 : 63,
      RainIntensity.heavy => isSnow ? 75 : 65,
    };
  }

  /// Likely rain is shown as rain, also when the model's own weather for the
  /// hour is dry: a plain cloud next to 90% is confusing.
  static int _codeWithChance(int code, int? chance, double temperature) =>
      code < _firstWetCode && (chance ?? 0) >= likelyRainChance
      ? (temperature <= _snowMaxC ? 71 : 51)
      : code;

  static DailyForecast _withChances(DailyForecast daily) => daily.copyWith(
    weatherCodes: [
      for (final (i, code) in daily.weatherCodes.indexed)
        _codeWithChance(code, daily.rainChanceAt(i), daily.maxTemps[i]),
    ],
  );
}
