import '../domain/models/weather_models.dart';
import '../l10n/l10n.dart';
import 'rain_intensity_scale.dart';

/// Such as "Light rain" or "Heavy snow".
String precipitationName(
  AppLocalizations l10n,
  RainIntensity? intensity, {
  required PrecipitationType type,
}) => switch ((type, intensity)) {
  (PrecipitationType.rain, RainIntensity.heavy) => l10n.weatherHeavyRain,
  (PrecipitationType.rain, RainIntensity.moderate) => l10n.weatherModerateRain,
  (PrecipitationType.rain, _) => l10n.weatherLightRain,
  (PrecipitationType.snow, RainIntensity.heavy) => l10n.weatherHeavySnow,
  (PrecipitationType.snow, RainIntensity.moderate) => l10n.weatherModerateSnow,
  (PrecipitationType.snow, _) => l10n.weatherLightSnow,
  (PrecipitationType.ice, RainIntensity.light || null) =>
    l10n.weatherLightFreezingRain,
  (PrecipitationType.ice, _) => l10n.weatherHeavyFreezingRain,
};
