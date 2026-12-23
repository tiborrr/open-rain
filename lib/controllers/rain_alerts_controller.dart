import 'package:flutter/foundation.dart';

import '../services/rain_alerts_platform.dart';
import '../services/rain_check_runner.dart';

enum RainAlertsStatus {
  /// Not known yet, or alerts do not exist on this platform.
  unavailable,

  /// The user has not decided: the dashboard offers alerts.
  offered,
  on,
  off,

  /// The user wants alerts, but the system does not allow notifications.
  blocked,
}

/// Whether the user gets rain alerts.
///
/// The system's permission question only comes after the user turns alerts on,
/// so it never appears before the app has shown what it does.
class RainAlertsController extends ChangeNotifier {
  RainAlertsController(this._platform, {this.onMoved});

  final RainAlertsPlatform _platform;

  /// Called after the user moved the alerts to the place on the dashboard.
  final Future<void> Function()? onMoved;

  RainAlertsStatus _status = RainAlertsStatus.unavailable;
  RainAlertsStatus get status => _status;
  bool _disposed = false;

  /// The place the alerts are for, once known.
  RainCheckLocation? get place => _place;
  RainCheckLocation? _place;

  /// Whether that place moves along with the device.
  bool get followsDevice => _followsDevice;
  bool _followsDevice = false;

  /// When the app last looked for rain (UTC). Read by [load].
  DateTime? get lastChecked => _lastChecked;
  DateTime? _lastChecked;

  /// No alerts at night.
  bool get isQuietAtNight => _isQuietAtNight;
  bool _isQuietAtNight = false;

  Future<void> setQuietAtNight(bool isQuiet) => _guard(() async {
    _isQuietAtNight = isQuiet;
    _notify();
    await RainCheckRunner.setQuietAtNight(isQuiet);
  });

  /// The place on the dashboard.
  ({RainCheckLocation place, bool isDevice})? _shown;

  /// The place on the dashboard when the alerts are for another one.
  RainCheckLocation? get otherPlace {
    final (shown, place) = (_shown?.place, _place);
    if (shown == null || place == null) return null;
    return shown.lat == place.lat && shown.lon == place.lon ? null : shown;
  }

  /// Tells which place the dashboard shows. The alerts follow the device, but
  /// looking at another city does not move them.
  Future<void> showPlace(
    double lat,
    double lon,
    String? name, {
    required bool isDevice,
  }) => _guard(() async {
    final shown = RainCheckLocation(lat: lat, lon: lon, name: name);
    _shown = (place: shown, isDevice: isDevice);
    final follows = await RainCheckRunner.followsDevice();
    if (follows == null || (follows && isDevice)) {
      await _moveTo(shown, isDevice: isDevice);
    }
    _notify();
  });

  /// Moves the alerts to the place on the dashboard.
  Future<void> moveHere() => _guard(() async {
    if (_shown case (:final place, :final isDevice)) {
      await _moveTo(place, isDevice: isDevice);
      _notify();
      await onMoved?.call();
    }
  });

  Future<void> _moveTo(
    RainCheckLocation place, {
    required bool isDevice,
  }) async {
    _place = place;
    await RainCheckRunner.saveLocation(place.lat, place.lon, name: place.name);
    // Until alerts are on, the place on the dashboard is only a guess.
    if (_status == RainAlertsStatus.on) {
      _followsDevice = isDevice;
      await RainCheckRunner.setFollowsDevice(isDevice);
    }
  }

  /// Reads the choice made before and resumes the checks if alerts are on.
  Future<void> load() => _guard(() async {
    if (!_platform.isSupported) return;
    await RainCheckRunner.saveUses24Hour(
      PlatformDispatcher.instance.alwaysUse24HourFormat,
    );
    _place ??= await RainCheckRunner.readLocation();
    _followsDevice = await RainCheckRunner.followsDevice() ?? false;
    _lastChecked = await RainCheckRunner.lastChecked();
    _isQuietAtNight = await RainCheckRunner.isQuietAtNight();
    final allowed = await _platform.hasPermission();
    var wanted = await RainCheckRunner.alertsEnabled();
    if (wanted == null && !await RainCheckRunner.alertsOffered()) {
      // Before version 1.13 the app asked at the first start, and that answer
      // was the choice. Only an earlier version has already saved a place. For
      // new users being allowed means nothing: until Android 12 every app is.
      if (allowed && _place != null) {
        await RainCheckRunner.setAlertsEnabled(wanted = true);
      } else {
        await RainCheckRunner.setAlertsOffered();
      }
    }
    switch (wanted) {
      case null:
        _set(RainAlertsStatus.offered);
      case false:
        _set(RainAlertsStatus.off);
      case true when !allowed:
        _set(RainAlertsStatus.blocked);
      case true:
        await _platform.start();
        _set(RainAlertsStatus.on);
    }
  });

  Future<void> turnOn() => _guard(() async {
    await RainCheckRunner.setAlertsEnabled(true);
    if (!await _platform.requestPermission()) {
      _set(RainAlertsStatus.blocked);
      return;
    }
    await _platform.start();
    _set(RainAlertsStatus.on);
    // The user turns alerts on for what they are looking at.
    await moveHere();
  });

  Future<void> turnOff() => _guard(() async {
    await RainCheckRunner.setAlertsEnabled(false);
    _set(RainAlertsStatus.off);
    await _platform.stop();
  });

  Future<void> _guard(Future<void> Function() action) async {
    try {
      await action();
    } catch (e, st) {
      debugPrint('Rain alerts: $e\n$st');
    }
  }

  void _set(RainAlertsStatus status) {
    _status = status;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
