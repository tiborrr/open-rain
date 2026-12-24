import 'package:flutter/widgets.dart' show BuildContext, Widget;
import 'package:flutter_weather/main.dart';
import 'package:http/http.dart' as http;

import 'canned_server.dart';

export 'canned_server.dart' show CannedServer;

/// The real app, except that [weather] answers its requests to Open-Meteo and
/// KNMI. The background map stays live: MapLibre does its own requests.
class CannedApp extends MyApp {
  const CannedApp(
    this.weather, {
    super.key,
    required super.rainNotifications,
    super.persistedKnmiApiKey,
  });

  final CannedWeather weather;

  /// The services take their `http.Client` here. Around `pumpWidget` this would
  /// not work on a device, where the build happens later, in a frame.
  @override
  Widget build(BuildContext context) => http.runWithClient(
    () => super.build(context),
    CannedServer(weather).client,
  );
}

/// The test dataset: weather the app can be shown without the live services, so
/// a screen looks the same whatever the weather is and whether or not KNMI has
/// quota left. `SMOKE_WEATHER` and `CannedApp` take these names.
///
/// Each one starts when its [CannedServer] is made, and the times below count
/// from then. From one rain series come the radar images, KNMI's series, and
/// Open-Meteo's 15 minutes, hours, days and weather codes, so they agree. Rain
/// moves over the map: the times are for Utrecht, another Dutch city gets it
/// earlier or later, and a place outside the radar gets it when Utrecht does.
enum CannedWeather {
  /// Rain from 20 to 80 minutes from now, on the radar too.
  rain(
    nearRain: [(20, 80, 4)],
    later: [(26, 5, 1.6), (75, 9, 2.4), (170, 4, 0.7)],
    looseShowers: true,
  ),

  /// Not a drop for two days.
  dry(
    later: [(61, 6, 1.2), (150, 10, 2.0)],
    sky: [0, 1, 2, 3],
    windSpeed: 12,
    windGust: 24,
    humidity: 68,
    airQuality: (18, 4.1, 44.0),
  ),

  /// It rains now and does not stop within the radar's two hours.
  steadyRain(
    nearRain: [(-150, 330, 3.2)],
    later: [(30, 6, 1.1)],
    temperature: 9,
    windSpeed: 26,
    windGust: 48,
    humidity: 94,
  ),

  /// Drizzle now, over in 40 minutes. Its last part is only drops.
  drizzle(
    nearRain: [(-60, 40, 0.9)],
    fallsAs: CannedFall.drizzle,
    sky: [3],
    humidity: 96,
  ),

  /// Never more than a few drops, below what the app calls rain.
  drops(nearRain: [(10, 90, 0.3)], fallsAs: CannedFall.drizzle),

  /// Three showers in two hours, dry in between.
  showers(
    nearRain: [(-10, 15, 3), (40, 60, 7), (85, 110, 2)],
    later: [(5, 2, 3), (22, 6, 1.5)],
    fallsAs: CannedFall.showers,
    looseShowers: true,
    sky: [2, 1, 3],
    windSpeed: 31,
    windGust: 58,
  ),

  /// A cloudburst in 15 minutes. Gives the heavy rain warning.
  downpour(
    nearRain: [(15, 45, 48)],
    fallsAs: CannedFall.showers,
    looseShowers: true,
    temperature: 21,
    windSpeed: 22,
    windGust: 61,
    humidity: 88,
  ),

  /// Thunder in 10 minutes. Gives the thunderstorm warning: its rain stays
  /// under the heavy rain warning, which goes first.
  thunderstorm(
    nearRain: [(10, 55, 14)],
    fallsAs: CannedFall.thunderstorm,
    temperature: 24,
    humidity: 84,
    windSpeed: 28,
    windGust: 76,
    airQuality: (58, 13.0, 118.0),
  ),

  /// It snows, and more snow comes tomorrow.
  snow(
    nearRain: [(-90, 100, 2.2)],
    later: [(24, 8, 1.4)],
    fallsAs: CannedFall.snow,
    temperature: -3,
    temperatureSwing: 1.5,
    humidity: 92,
    airQuality: (47, 21.0, 38.0),
  ),

  /// Rain on frozen ground from 30 minutes from now. Gives the ice warning.
  freezingRain(
    nearRain: [(30, 100, 1.8)],
    fallsAs: CannedFall.freezingRain,
    temperature: -2,
    temperatureSwing: 1,
    humidity: 95,
  ),

  /// Dry and about 37 °C, at any time of the day so that the heat warning
  /// always shows. The worst air quality.
  heat(
    sky: [0, 0, 1],
    temperature: 29,
    temperatureSwing: 8,
    isHottestNow: true,
    humidity: 28,
    windSpeed: 9,
    windGust: 21,
    airQuality: (112, 31.0, 246.0),
  ),

  /// Gusts of 118 km/h and little rain.
  storm(
    nearRain: [(35, 60, 1.6)],
    later: [(8, 4, 2.2)],
    fallsAs: CannedFall.showers,
    windSpeed: 74,
    windGust: 118,
    humidity: 78,
  ),

  /// Fog and frost, no wind, poor air.
  fog(
    sky: [45, 45, 48],
    temperature: -1,
    temperatureSwing: 2,
    humidity: 100,
    windSpeed: 3,
    windGust: 7,
    airQuality: (71, 47.0, 9.0),
  ),

  /// The radar sees a shower that Open-Meteo's model does not.
  radarOnly(
    nearRain: [(25, 55, 5)],
    fallsAs: CannedFall.showers,
    looseShowers: true,
    modelSeesRain: false,
    sky: [2, 3],
  ),

  /// Rain from Open-Meteo, but KNMI refuses every request: its limit is used up.
  radarQuota(nearRain: [(20, 80, 4)], fault: CannedFault.radarQuota),

  /// Rain from Open-Meteo, but KNMI's server only gives errors.
  radarDown(nearRain: [(20, 80, 4)], fault: CannedFault.radarDown),

  /// KNMI answers, but has made no new images for two hours.
  radarOutdated(nearRain: [(20, 80, 4)], fault: CannedFault.radarOutdated),

  /// Rain from Open-Meteo, but KNMI never answers.
  radarSlow(nearRain: [(20, 80, 4)], fault: CannedFault.radarSlow),

  /// Rain, no air quality, and no rain chance or amount for the last days.
  gaps(nearRain: [(20, 80, 4)], fault: CannedFault.gaps),

  /// Nothing answers.
  offline(fault: CannedFault.offline);

  const CannedWeather({
    this.nearRain = const [],
    this.later = const [],
    this.fallsAs = CannedFall.rain,
    this.looseShowers = false,
    this.modelSeesRain = true,
    this.sky = const [3, 3, 2],
    this.temperature = 8,
    this.temperatureSwing = 3,
    this.isHottestNow = false,
    this.humidity = 81,
    this.windSpeed = 18,
    this.windGust = 34,
    this.airQuality = (32, 8.4, 51.0),
    this.fault = CannedFault.none,
  });

  /// (from, to, peak): minutes from the start, and mm/h halfway. Within the
  /// radar's reach.
  final List<(int, int, double)> nearRain;

  /// (from, length, peak): hours from the start, and mm/h halfway. At least four
  /// hours ahead, so only Open-Meteo knows about it.
  final List<(int, int, double)> later;

  final CannedFall fallsAs;

  /// Showers elsewhere on the map. None come over Utrecht.
  final bool looseShowers;
  final bool modelSeesRain;

  /// The weather codes of dry hours, in turn.
  final List<int> sky;

  /// The day's average in °C, and how far the afternoon is above it.
  final double temperature;
  final double temperatureSwing;

  /// Whether the start is the hottest moment, not 15:00.
  final bool isHottestNow;
  final int humidity;

  /// km/h.
  final double windSpeed;
  final double windGust;

  /// (European AQI, PM2.5, ozone).
  final (int, double, double) airQuality;
  final CannedFault fault;
}

/// What falls, with its WMO weather codes from light to heavy.
enum CannedFall {
  rain,
  drizzle,
  showers,
  thunderstorm,
  snow,
  freezingRain;

  /// Open-Meteo's code for [rate] in mm/h. It calls light rain drizzle.
  int codeAt(double rate) => switch (this) {
    rain when rate >= 1.3 => rate < 2.5 ? 61 : (rate < 7.6 ? 63 : 65),
    rain || drizzle => rate < 0.5 ? 51 : (rate < 1 ? 53 : 55),
    showers => rate < 2.5 ? 80 : (rate < 7.6 ? 81 : 82),
    thunderstorm => rate < 7.6 ? 95 : 96,
    snow => rate < 1 ? 71 : (rate < 2.5 ? 73 : 75),
    freezingRain => rate < 2.5 ? 66 : 67,
  };
}

enum CannedFault {
  none,
  radarQuota,
  radarDown,
  radarOutdated,
  radarSlow,
  gaps,
  offline,
}
