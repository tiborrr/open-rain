import 'package:material_ui/material_ui.dart';

import '../domain/models/weather_models.dart';
import '../l10n/l10n.dart';
import '../utils/weather_units.dart';
import 'section_header.dart';
import 'weather_tiles.dart';

/// The weather at this moment in pictures: a tile for each part of it.
class CurrentConditionsCard extends StatelessWidget {
  final CurrentWeather current;

  /// Replaces "currently" when the weather is not current any more.
  final String? heading;
  final WeatherUnits units;

  /// The rain now (mm/h) from the radar, when there is one.
  final double? radarMmPerHour;

  /// For the highest UV index of today.
  final DayDetails today;

  const CurrentConditionsCard({
    super.key,
    required this.current,
    this.heading,
    this.units = WeatherUnits.metric,
    this.radarMmPerHour,
    this.today = const DayDetails(),
  });

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SectionHeader(heading ?? context.l10n.currentlyHeading),
      const SizedBox(height: 12),
      WeatherTileGrid([
        RainRateTile(
          mmPerHour: radarMmPerHour ?? current.precipitationMmPerHour,
          units: units,
        ),
        WindTile(
          speed: current.windSpeed,
          gust: current.windGust,
          direction: current.windDirection,
          units: units,
        ),
        if (current.uvIndex case final uvIndex?)
          UvTile(uvIndex: uvIndex, highestToday: today.uvIndex),
        HumidityTile(
          humidity: current.humidity,
          temperature: current.temperature,
          units: units,
        ),
      ]),
    ],
  );
}
