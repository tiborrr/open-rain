import '../domain/models/weather_models.dart';

/// The widget on the device's home screen. It shows the rain at the place of
/// the rain alerts.
abstract interface class RainWidgetPlatform {
  /// Lets the widget ask for new weather while the app is closed. Call it at
  /// each start of the app.
  Future<void> initialize();

  /// Whether the app can ask the system to add the widget.
  Future<bool> canAdd();

  /// Asks the system to add the widget. The user confirms that.
  Future<void> add();

  /// Shows [weather], when there is a widget and it is for that place.
  Future<void> show(WeatherData weather);

  /// Gets new weather for the widget soon, such as after its place changed.
  Future<void> refresh();
}
