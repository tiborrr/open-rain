import '../domain/models/weather_models.dart';
import 'rain_widget_platform.dart';

/// A browser has no home screen widgets.
class RainWidgetService implements RainWidgetPlatform {
  const RainWidgetService();

  @override
  Future<void> initialize() async {}
  @override
  Future<bool> canAdd() async => false;
  @override
  Future<void> add() async {}
  @override
  Future<void> show(WeatherData weather) async {}
  @override
  Future<void> refresh() async {}
}
