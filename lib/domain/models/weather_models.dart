import '../../utils/rain_intensity_scale.dart';

class WeatherData {
  final CurrentWeather current;
  final HourlyForecast hourly;
  final MinutelyForecast minutely;
  final DailyForecast daily;
  final Duration utcOffset;
  final String timezone;
  final WeatherAlert? alert;
  final AirQuality? airQuality;

  /// When this weather came from the network (UTC), or `null` when unknown.
  final DateTime? updatedAt;

  /// True when newer weather could not be fetched and this is older data.
  final bool updateFailed;

  WeatherData({
    required this.current,
    required this.hourly,
    required this.minutely,
    required this.daily,
    required this.utcOffset,
    required this.timezone,
    this.alert,
    this.airQuality,
    this.updatedAt,
    this.updateFailed = false,
  });

  WeatherData copyWith({
    CurrentWeather? current,
    HourlyForecast? hourly,
    MinutelyForecast? minutely,
    DailyForecast? daily,
    Duration? utcOffset,
    String? timezone,
    WeatherAlert? Function()? alert,
    AirQuality? airQuality,
    DateTime? updatedAt,
    bool? updateFailed,
  }) {
    return WeatherData(
      current: current ?? this.current,
      hourly: hourly ?? this.hourly,
      minutely: minutely ?? this.minutely,
      daily: daily ?? this.daily,
      utcOffset: utcOffset ?? this.utcOffset,
      timezone: timezone ?? this.timezone,
      alert: alert == null ? this.alert : alert(),
      airQuality: airQuality ?? this.airQuality,
      updatedAt: updatedAt ?? this.updatedAt,
      updateFailed: updateFailed ?? this.updateFailed,
    );
  }

  /// Whether what falls at [utc] is snow. The radar does not tell.
  bool isSnowAt(DateTime utc) {
    final hour = hourly.indexAt(utc);
    final isNow = utc.difference(DateTime.now()).inMinutes < 5;
    return isSnowCode(
      isNow || hour == null ? current.weatherCode : hourly.weatherCodes[hour],
    );
  }

  /// The WMO weather codes for snow.
  static bool isSnowCode(int code) =>
      const {71, 73, 75, 77, 85, 86}.contains(code);

  /// The weather code for now, made to agree with [minutely] when that comes
  /// from the radar: the model can miss a shower, or see one that is not there.
  int codeNow(DateTime utc) {
    final code = current.weatherCode;
    final mmPerHour = minutely.isRadar ? minutely.intensityAt(utc) : null;
    // Codes from 95 are thunderstorms, which the radar cannot rule out.
    if (mmPerHour == null || code >= 95) return code;
    final isWet = code >= 51;
    if (mmPerHour < RainIntensity.dropsMinMmPerHour) return isWet ? 3 : code;
    if (isWet) return code;
    if (mmPerHour < RainIntensity.light.minMmPerHour) return 51;
    return switch (RainIntensity.of(mmPerHour)) {
      RainIntensity.light => 61,
      RainIntensity.moderate => 63,
      RainIntensity.heavy => 65,
    };
  }

  /// The current time at the weather location.
  DateTime get localNow => DateTime.now().toUtc().add(utcOffset);

  /// Parses a time string from the API.
  /// If [offsetSeconds] is provided, it assumes the input is local time and converts it to UTC.
  static DateTime parseTime(String t, [int offsetSeconds = 0]) {
    if (t.contains('T')) {
      final dt = DateTime.parse(t.endsWith('Z') ? t : '${t}Z');
      return dt.subtract(Duration(seconds: offsetSeconds));
    } else {
      final dt = DateTime.parse('${t}T00:00:00Z');
      return dt.subtract(Duration(seconds: offsetSeconds));
    }
  }
}

class CurrentWeather {
  final double temperature;
  final int humidity;

  /// Precipitation (mm) in the preceding 15 minutes.
  final double precipitation;
  final int weatherCode;

  /// Wind gusts in km/h.
  final double windGust;

  /// Average wind in km/h, when known.
  final double? windSpeed;

  /// What the temperature feels like in °C, when known.
  final double? feelsLike;
  final bool isDay;

  /// The coordinates the weather was requested for.
  final double lat;
  final double lon;

  CurrentWeather({
    required this.temperature,
    required this.humidity,
    required this.precipitation,
    required this.weatherCode,
    required this.windGust,
    required this.lat,
    required this.lon,
    this.windSpeed,
    this.feelsLike,
    this.isDay = true,
  });

  /// [precipitation] as an intensity in mm/h, like the rain chart.
  double get precipitationMmPerHour =>
      precipitation * MinutelyForecast.openMeteoStepsPerHour;

  factory CurrentWeather.fromJson(Map<String, dynamic> json) {
    return CurrentWeather(
      temperature: (json['temperature_2m'] as num).toDouble(),
      humidity: (json['relative_humidity_2m'] as num).toInt(),
      precipitation: (json['precipitation'] as num).toDouble(),
      weatherCode: (json['weather_code'] as num).toInt(),
      windGust: (json['wind_gusts_10m'] as num).toDouble(),
      windSpeed: (json['wind_speed_10m'] as num?)?.toDouble(),
      feelsLike: (json['apparent_temperature'] as num?)?.toDouble(),
      isDay: json['is_day'] != 0,
      lat: (json['latitude'] as num).toDouble(),
      lon: (json['longitude'] as num).toDouble(),
    );
  }
}

class HourlyForecast {
  final List<DateTime> times;
  final List<double> temperatures;
  /// The weather in the hour that starts at each of [times].
  final List<int> weatherCodes;

  /// Chance of precipitation (%) in the hour that starts at each of [times].
  /// `null` when unknown; may be shorter than [times].
  final List<int?> rainChances;

  /// Whether each of [times] is in daylight; may be shorter than [times].
  final List<bool> daylight;

  HourlyForecast({
    required this.times,
    required this.temperatures,
    required this.weatherCodes,
    this.rainChances = const [],
    this.daylight = const [],
  });

  int? rainChanceAt(int index) =>
      index < rainChances.length ? rainChances[index] : null;

  bool isDayAt(int index) => index >= daylight.length || daylight[index];

  /// The index of the hour that holds [utc], or `null` outside the forecast.
  int? indexAt(DateTime utc) {
    final index = times.lastIndexWhere((t) => !t.isAfter(utc));
    if (index < 0 || utc.difference(times[index]).inMinutes >= 60) return null;
    return index;
  }

  factory HourlyForecast.fromJson(
    Map<String, dynamic> json, [
    int offsetSeconds = 0,
  ]) {
    // Open-Meteo gives the rain, and with it the code, for the *preceding*
    // hour. The hour that starts at times[i] has the values of the next entry.
    final codes = [
      for (final c in json['weather_code'] as List) (c as num).toInt(),
    ];
    return HourlyForecast(
      times: (json['time'] as List)
          .map((t) => WeatherData.parseTime(t.toString(), offsetSeconds))
          .toList(),
      temperatures: (json['temperature_2m'] as List)
          .map((t) => (t as num).toDouble())
          .toList(),
      weatherCodes: [...codes.skip(1), if (codes.isNotEmpty) codes.last],
      rainChances: [
        for (final c
            in (json['precipitation_probability'] as List? ?? const []).skip(1))
          (c as num?)?.round(),
      ],
      daylight: [
        for (final d in json['is_day'] as List? ?? const []) d != 0,
      ],
    );
  }
}

class MinutelyForecast {
  /// The start of each step (UTC). A step lasts until the next one.
  final List<DateTime> times;

  /// Rain intensity in mm/h in each step, whatever the source's step length.
  final List<double> precipitation;

  /// Snowfall in each step, when known; may be shorter than [times].
  final List<double> snowfall;

  /// True for KNMI's radar nowcast, false for Open-Meteo's model.
  final bool isRadar;

  MinutelyForecast({
    required this.times,
    required this.precipitation,
    this.snowfall = const [],
    this.isRadar = false,
    this.fetchedAt,
  });

  /// When this came from the network (UTC), if that differs from the rest of
  /// the weather.
  final DateTime? fetchedAt;

  /// The intensity (mm/h) at [utc], or `null` outside the series.
  double? intensityAt(DateTime utc) {
    final index = times.lastIndexWhere((t) => !t.isAfter(utc));
    if (index < 0 || !times[index].add(step).isAfter(utc)) return null;
    return precipitation[index];
  }

  bool isSnowAt(int index) => index < snowfall.length && snowfall[index] > 0;

  /// Open-Meteo's `minutely_15` steps per hour. Its `precipitation` is the mm
  /// that fell in the preceding 15 minutes, so this turns it into mm/h.
  static const int openMeteoStepsPerHour = 4;

  static const Duration openMeteoStep = Duration(minutes: 15);

  /// The length of one step.
  Duration get step =>
      times.length < 2 ? openMeteoStep : times[1].difference(times[0]);

  /// Parses Open-Meteo's `minutely_15` block, converting precipitation from
  /// mm per 15 minutes to mm/h.
  ///
  /// Open-Meteo stamps each sum with the *end* of its 15 minutes. [times]
  /// holds the start of each step, so the stamps move back by one step.
  factory MinutelyForecast.fromJson(
    Map<String, dynamic> json, [
    int offsetSeconds = 0,
  ]) {
    return MinutelyForecast(
      times: (json['time'] as List)
          .map(
            (t) => WeatherData.parseTime(
              t.toString(),
              offsetSeconds,
            ).subtract(openMeteoStep),
          )
          .toList(),
      precipitation: (json['precipitation'] as List)
          .map((p) => (p as num).toDouble() * openMeteoStepsPerHour)
          .toList(),
      snowfall: [
        for (final s in json['snowfall'] as List? ?? const [])
          (s as num? ?? 0).toDouble(),
      ],
    );
  }

  /// Returns the entry of [times] closest to [epochMsUtc] (UTC milliseconds).
  ///
  /// Used by the precipitation chart scrubber to snap touch positions onto the
  /// plotted timeline instead of arbitrary axis pixels. Returns `null` when
  /// [times] is empty. On exact ties, the earlier timestamp wins so the
  /// behavior is deterministic.
  DateTime? nearestTimeUtcToMillis(int epochMsUtc) {
    if (times.isEmpty) return null;
    DateTime best = times.first;
    int bestDiff = (best.millisecondsSinceEpoch - epochMsUtc).abs();
    for (int i = 1; i < times.length; i++) {
      final t = times[i];
      final diff = (t.millisecondsSinceEpoch - epochMsUtc).abs();
      if (diff < bestDiff) {
        best = t;
        bestDiff = diff;
      }
    }
    return best;
  }
}

class DailyForecast {
  final List<DateTime> times;
  final List<double> maxTemps;
  final List<double> minTemps;
  final List<int> weatherCodes;

  /// Precipitation (mm) per day; may be shorter than [times].
  final List<double?> precipitationSums;

  /// Highest chance of precipitation (%) per day; may be shorter than [times].
  final List<int?> rainChances;

  DailyForecast({
    required this.times,
    required this.maxTemps,
    required this.minTemps,
    required this.weatherCodes,
    this.precipitationSums = const [],
    this.rainChances = const [],
  });

  double? precipitationSumAt(int index) =>
      index < precipitationSums.length ? precipitationSums[index] : null;

  int? rainChanceAt(int index) =>
      index < rainChances.length ? rainChances[index] : null;

  factory DailyForecast.fromJson(
    Map<String, dynamic> json, [
    int offsetSeconds = 0,
  ]) {
    return DailyForecast(
      times: (json['time'] as List)
          .map((t) => WeatherData.parseTime(t.toString(), offsetSeconds))
          .toList(),
      maxTemps: (json['temperature_2m_max'] as List)
          .map((t) => (t as num).toDouble())
          .toList(),
      minTemps: (json['temperature_2m_min'] as List)
          .map((t) => (t as num).toDouble())
          .toList(),
      weatherCodes: (json['weather_code'] as List)
          .map((c) => (c as num).toInt())
          .toList(),
      precipitationSums: [
        for (final p in json['precipitation_sum'] as List? ?? const [])
          (p as num?)?.toDouble(),
      ],
      rainChances: [
        for (final c
            in json['precipitation_probability_max'] as List? ?? const [])
          (c as num?)?.round(),
      ],
    );
  }
}

/// What an alert warns about. The UI shows a translated title and message
/// for each kind.
enum WeatherAlertKind {
  /// Heavy rain in the next 2 hours.
  heavyRain,

  /// Extreme heat now.
  heat,
}

class WeatherAlert {
  final WeatherAlertKind kind;

  const WeatherAlert({required this.kind});
}

/// European AQI bands. The UI shows translated advice for each.
enum AirQualityLevel { good, fair, moderate, poor, veryPoor }

class AirQuality {
  final int aqi;
  final double pm2_5;
  final double ozone;

  AirQuality({required this.aqi, required this.pm2_5, required this.ozone});

  /// `null` when a value is missing.
  static AirQuality? tryParse(Map<String, dynamic> json) {
    if (json case {
      'european_aqi': num _,
      'pm2_5': num _,
      'ozone': num _,
    }) {
      return AirQuality._fromJson(json);
    }
    return null;
  }

  factory AirQuality._fromJson(Map<String, dynamic> json) {
    return AirQuality(
      aqi: (json['european_aqi'] as num).toInt(),
      pm2_5: (json['pm2_5'] as num).toDouble(),
      ozone: (json['ozone'] as num).toDouble(),
    );
  }

  AirQualityLevel get level => switch (aqi) {
        <= 20 => AirQualityLevel.good,
        <= 40 => AirQualityLevel.fair,
        <= 60 => AirQualityLevel.moderate,
        <= 80 => AirQualityLevel.poor,
        _ => AirQualityLevel.veryPoor,
      };
}
