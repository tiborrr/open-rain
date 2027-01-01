import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';

import '../constants/knmi_radar_constants.dart';
import '../data/repositories/settings_repository.dart';
import '../domain/models/dashboard_layout.dart';
import '../domain/models/precipitation_nowcast.dart';
import '../domain/models/radar_frame.dart';
import '../domain/models/weather_models.dart';
import '../providers/location_provider.dart';
import '../providers/radar_provider.dart';
import '../services/precipitation_nowcast_service.dart';
import '../utils/command.dart';
import '../utils/result.dart';
import '../utils/weather_units.dart';

/// User intent for the dashboard load command.
///
/// `null` ⇒ use GPS. Non-null ⇒ pinned location with display [name].
class LocationSelection {
  const LocationSelection({
    required this.lat,
    required this.lon,
    required this.name,
  });

  final double lat;
  final double lon;

  /// `null` when the place has no name: the UI shows "Current Location".
  final String? name;
}

/// Reports a place the dashboard shows. [isDevice] is true for the device's
/// own location, false for a city the user picked.
typedef PlaceListener =
    Future<void> Function(
      double lat,
      double lon,
      String? name, {
      required bool isDevice,
    });

/// KNMI refuses the API key the user entered.
class KnmiKeyRejected implements Exception {
  const KnmiKeyRejected();
}

/// View-model for the dashboard screen.
///
/// State (data, name, error message) is plain fields. Async work is
/// expressed as [Command]s so the view can listen to running/error state
/// without the view-model managing a `HomeStatus` enum + ad-hoc booleans.
///
/// Commands:
///   * [loadDashboard]  — `Command1<void, LocationSelection?>`
///                        (`null` ⇒ resolve via GPS)
///   * [searchCities]   — `Command1<List<LocationResult>, String>`
class HomeViewModel extends ChangeNotifier {
  HomeViewModel({
    required this._nowcastService,
    required this._locationProvider,
    SettingsRepository? settingsRepository,
    this._radarProvider,
    this._onLocationResolved,
    this._onWeather,
  })  : _settingsRepository = settingsRepository ?? SharedPreferencesSettingsRepository() {
    // Both use the newest call: picking a city must not be ignored because
    // the previous one still loads.
    loadDashboard = Command1<void, LocationSelection?>(
      _loadDashboard,
      latestWins: true,
    );
    searchCities = Command1<List<LocationResult>, String>(
      _searchCities,
      latestWins: true,
    );
    updateKnmiApiKey = Command1<void, String?>(_updateKnmiApiKey);
    loadDashboard.addListener(_applyPendingLocation);
    _settingsLoaded = _loadInitialSettings();
  }

  final PrecipitationNowcastService _nowcastService;
  final LocationProvider _locationProvider;
  final SettingsRepository _settingsRepository;
  final RadarProvider? _radarProvider;
  String? _knmiApiKey;

  /// Optional callback fired whenever the dashboard has resolved a
  /// concrete (lat, lon). The rain alerts use it to follow the device.
  /// Not called for the fallback city: nobody asked for alerts there.
  final PlaceListener? _onLocationResolved;

  /// Called with the weather on the dashboard, once the radar has answered too.
  final Future<void> Function(WeatherData weather)? _onWeather;

  static const int _maxRecentPlaces = 5;
  late final Future<void> _settingsLoaded;
  List<LocationResult> _recentPlaces = const [];

  StreamSubscription<ResolvedLocation>? _locationSubscription;
  StreamSubscription<PrecipitationNowcast>? _nowcastSubscription;
  bool _useGps = true;

  /// Where the device moved to while a load was running.
  LocationSelection? _pendingLocation;

  /// Set by [resetToGps]: the user asked for their location, so the system
  /// may now ask for permission.
  bool _mayAskPermission = false;
  bool _hasAskedPermission = false;
  bool _needsLocationChoice = false;
  WeatherUnits _units = WeatherUnits.forLocale(
    PlatformDispatcher.instance.locale,
  );
  DashboardLayout _dashboardLayout = const DashboardLayout();
  LocationSelection? _manualLocation;

  /// Set by [refresh] so the *next* dashboard load bypasses the radar cache.
  /// Consumed (and cleared) inside [_loadDashboard] to avoid sticky forced
  /// refreshes on subsequent background polls.
  bool _forceRadarRefresh = false;

  /// Counts dashboard loads: a load that is no longer the newest stops.
  int _loadId = 0;
  Completer<Result<void>>? _pendingLoad;
  bool _loadFailed = false;

  WeatherData? _weatherData;
  List<RadarFrame> _radarFrames = const [];
  String? _currentLocationName;

  /// Whether [weatherData] is for where the device is, or was.
  bool _showsDevice = false;
  bool _usingFallbackLocation = false;
  bool _isResolvingLocation = false;
  bool _isRadarLoading = false;
  bool _isUserRefreshPending = false;
  bool _disposed = false;

  /// Run the dashboard load. Argument `null` ⇒ resolve via GPS.
  late final Command1<void, LocationSelection?> loadDashboard;

  /// City search. Argument is the user's query string.
  late final Command1<List<LocationResult>, String> searchCities;

  /// Update KNMI API key in settings and sync with radar provider.
  late final Command1<void, String?> updateKnmiApiKey;

  // ---------------------------------------------------------------------------
  // View-model state (read by the UI)
  // ---------------------------------------------------------------------------

  bool get useGps => _useGps;
  WeatherUnits get units => _units;

  /// What the dashboard shows, and in what order.
  DashboardLayout get dashboardLayout => _dashboardLayout;

  /// True at the first start: the app explains why it wants the location, and
  /// the user picks between that and a city. There is no weather yet.
  bool get needsLocationChoice => _needsLocationChoice && _weatherData == null;
  WeatherData? get weatherData => _weatherData;
  List<RadarFrame> get radarFrames => _radarFrames;
  /// `null` when the place has no name: the UI shows "Current Location".
  String? get currentLocationName => _currentLocationName;
  String? get knmiApiKey => _knmiApiKey;

  /// Places picked before, newest first.
  List<LocationResult> get recentPlaces => _recentPlaces;

  /// True when newer weather could not be fetched. [weatherData] is then
  /// older data, or `null` when there is none at all.
  bool get updateFailed =>
      _loadFailed || (_weatherData?.updateFailed ?? false);

  /// True when the device location was unavailable and the dashboard shows
  /// the default city (the load itself still succeeded, so this is *not* the
  /// command error).
  bool get usingFallbackLocation => _usingFallbackLocation;

  /// True only on the first load before any data is available.
  bool get isInitialLoading => loadDashboard.running && _weatherData == null;

  /// True while resolving the device's GPS location before fetching weather.
  bool get isResolvingLocation => _isResolvingLocation;

  /// True while radar frames and the KNMI precipitation series at the pin
  /// are still loading in the background.
  bool get isRadarLoading => _isRadarLoading;

  /// True after an explicit user [refresh] until its radar fetch finishes.
  bool get isUserRefreshPending => _isUserRefreshPending;

  // ---------------------------------------------------------------------------
  // User intent helpers
  // ---------------------------------------------------------------------------

  /// Shows [place] and remembers it for the next start.
  Future<void> selectPlace(LocationResult place) {
    _recentPlaces = [
      place,
      for (final p in _recentPlaces)
        if (p != place) p,
    ].take(_maxRecentPlaces).toList();
    unawaited(_save(() async {
      await _settingsRepository.saveSelectedPlace(place);
      await _settingsRepository.saveRecentPlaces(_recentPlaces);
    }));
    return setManualLocation(place.lat, place.lon, place.name);
  }

  /// Reloads in the background (timer, app resume). Leaves a load that is
  /// already running alone.
  Future<void> poll() async {
    if (loadDashboard.running) return;
    if (needsLocationChoice && await _locationProvider.needsPermission()) {
      return;
    }
    await loadDashboard.execute(null);
  }

  Future<void> setUnits(WeatherUnits units) {
    _units = units;
    notifyListeners();
    return _save(() async {
      await _settingsRepository.saveUseImperialUnits(
        units == WeatherUnits.imperial,
      );
      // The home screen widget has these units too. A load that still runs
      // shows its weather there when it is done.
      if (_weatherData case final weather? when !_isRadarLoading) {
        await _onWeather?.call(weather);
      }
    });
  }

  Future<void> setDashboardLayout(DashboardLayout layout) {
    _dashboardLayout = layout;
    notifyListeners();
    return _save(() => _settingsRepository.saveDashboardLayout(layout));
  }

  /// Loads again soon when there is no weather, or no radar where there should
  /// be one, instead of at the next [poll]. Meant to be called every minute.
  Future<void> pollIfIncomplete() async {
    final weather = _weatherData;
    if (weather == null) return poll();
    final lat = weather.current.lat;
    final lon = weather.current.lon;
    final lacksSeries =
        !weather.minutely.isRadar &&
        (_radarProvider?.hasPointNowcast(lat, lon) ??
            KnmiRadarConstants.covers(lat, lon));
    final lacksFrames =
        _radarFrames.isEmpty &&
        (_radarProvider?.covers(lat, lon) ??
            KnmiRadarConstants.covers(lat, lon));
    final lacksRadar = lacksSeries || lacksFrames;
    final lastLoad = _lastLoadAt;
    if (!lacksRadar ||
        _isRadarLoading ||
        (lastLoad != null &&
            clock.now().difference(lastLoad) < _radarRetryInterval)) {
      return;
    }
    await poll();
  }

  static const Duration _radarRetryInterval = Duration(minutes: 3);
  DateTime? _lastLoadAt;

  Future<void> _save(Future<void> Function() write) async {
    try {
      await write();
    } catch (e) {
      debugPrint('HomeViewModel: could not save: $e');
    }
  }

  Future<void> setManualLocation(double lat, double lon, String name) {
    _useGps = false;
    _manualLocation = LocationSelection(lat: lat, lon: lon, name: name);
    _currentLocationName = name;
    _usingFallbackLocation = false;
    _isResolvingLocation = false;
    _isRadarLoading = true;
    _isUserRefreshPending = false;
    final isDifferent = _weatherData == null ||
        _weatherData!.current.lat != lat ||
        _weatherData!.current.lon != lon;
    if (isDifferent) {
      _weatherData = null;
      _radarFrames = const [];
    }
    notifyListeners();
    return loadDashboard.execute(
      LocationSelection(lat: lat, lon: lon, name: name),
    );
  }

  Future<void> resetToGps() {
    _useGps = true;
    _mayAskPermission = true;
    _manualLocation = null;
    unawaited(_save(() => _settingsRepository.saveSelectedPlace(null)));
    _currentLocationName = null;
    _usingFallbackLocation = false;
    _isResolvingLocation = true;
    _isRadarLoading = true;
    _isUserRefreshPending = false;
    notifyListeners();
    return loadDashboard.execute(null);
  }

  /// User-initiated refresh. Forces the radar provider to bypass its on-disk
  /// cache so stale frames (e.g. a cached timeline whose newest frame has
  /// already aged out of the KNMI nowcast window) get replaced instead of
  /// re-served. Location and selection semantics are preserved: if the user
  /// pinned a manual location, we refresh *that* location.
  Future<void> refresh({LocationSelection? selection}) {
    _forceRadarRefresh = true;
    _isRadarLoading = true;
    _isUserRefreshPending = true;
    _nowcastService.invalidateCaches();
    notifyListeners();
    return loadDashboard.execute(selection);
  }

  // ---------------------------------------------------------------------------
  // Lifecycle
  // ---------------------------------------------------------------------------

  /// Follows the device from the first position on. Not earlier: without
  /// permission the stream ends, and in a browser it asks for permission.
  void _followDevice() {
    _locationSubscription ??= _locationProvider
        .getSignificantLocationUpdates()
        .listen(
      (location) {
        _pendingLocation = LocationSelection(
          lat: location.lat,
          lon: location.lon,
          name: location.name,
        );
        _applyPendingLocation();
      },
      onError: (Object error) {
        debugPrint('Location stream error: $error');
      },
    );
  }

  void _applyPendingLocation() {
    final location = _pendingLocation;
    if (location == null || loadDashboard.running) return;
    _pendingLocation = null;
    final shown = _weatherData?.current;
    if (!_useGps ||
        (shown?.lat == location.lat && shown?.lon == location.lon)) {
      return;
    }
    unawaited(loadDashboard.execute(location));
  }

  @override
  void dispose() {
    _disposed = true;
    _loadId++;
    _locationSubscription?.cancel();
    _nowcastSubscription?.cancel();
    loadDashboard.dispose();
    searchCities.dispose();
    updateKnmiApiKey.dispose();
    super.dispose();
  }

  Future<void> _loadInitialSettings() async {
    _knmiApiKey = await _settingsRepository.getKnmiApiKey();
    final place = await _settingsRepository.getSelectedPlace();
    final recent = await _settingsRepository.getRecentPlaces();
    final useImperial = await _settingsRepository.getUseImperialUnits();
    final layout = await _settingsRepository.getDashboardLayout();
    if (_disposed) return;
    _dashboardLayout = layout;
    if (useImperial != null) {
      _units = useImperial ? WeatherUnits.imperial : WeatherUnits.metric;
    }
    // The user may already have picked a place while this was loading.
    if (_recentPlaces.isEmpty) _recentPlaces = recent;
    if (place != null && _useGps && _manualLocation == null) {
      _useGps = false;
      _manualLocation = LocationSelection(
        lat: place.lat,
        lon: place.lon,
        name: place.name,
      );
    }
    notifyListeners();
  }

  Future<Result<void>> _updateKnmiApiKey(String? key) async {
    try {
      final radar = _radarProvider;
      if (key != null && !(await radar?.acceptsKey(key) ?? true)) {
        return const Result.err(KnmiKeyRejected());
      }
      await _settingsRepository.saveKnmiApiKey(key);
      _knmiApiKey = (key == null || key.trim().isEmpty) ? null : key.trim();
      radar?.setApiKey(_knmiApiKey);
      notifyListeners();
      await refresh();
      return const Result.ok(null);
    } catch (e) {
      return Result.err(e is Exception ? e : Exception(e.toString()));
    }
  }

  // ---------------------------------------------------------------------------
  // Command implementations
  // ---------------------------------------------------------------------------

  Future<Result<void>> _loadDashboard(LocationSelection? selection) async {
    final loadId = ++_loadId;
    _lastLoadAt = clock.now();
    bool isReplaced() => loadId != _loadId;
    // Release whoever waits for the load this one replaces.
    if (_pendingLoad case final pending? when !pending.isCompleted) {
      pending.complete(const Result.ok(null));
    }
    _pendingLoad = null;
    _isRadarLoading = true;
    final needsGps = selection == null && (_useGps || _manualLocation == null);
    if (needsGps) {
      _isResolvingLocation = true;
    }
    // No events come after `cancel`, so there is no need to wait for it.
    unawaited(_nowcastSubscription?.cancel());
    _nowcastSubscription = null;
    if (selection == null) await _settingsLoaded;
    if (isReplaced()) return const Result.ok(null);

    final mayAskPermission = _mayAskPermission;
    _mayAskPermission = false;
    _hasAskedPermission |= mayAskPermission;
    _needsLocationChoice = false;
    if (selection == null && _useGps && !_hasAskedPermission) {
      final needsPermission = await _locationProvider.needsPermission();
      if (isReplaced()) return const Result.ok(null);
      if (needsPermission) {
        _needsLocationChoice = true;
        _isResolvingLocation = false;
        _isRadarLoading = false;
        _isUserRefreshPending = false;
        notifyListeners();
        return const Result.ok(null);
      }
    }

    final ({double lat, double lon, String? name, bool isFallback}) resolved;
    try {
      resolved = await _resolveLocation(
        selection,
        askPermission: mayAskPermission,
      );
    } finally {
      if (!isReplaced()) _isResolvingLocation = false;
    }
    if (isReplaced()) return const Result.ok(null);
    final lat = resolved.lat;
    final lon = resolved.lon;

    final isDifferent = _weatherData == null ||
        _weatherData!.current.lat != lat ||
        _weatherData!.current.lon != lon;

    final isDevice = _useGps && !resolved.isFallback;
    void showPlace() {
      _currentLocationName = resolved.name;
      _usingFallbackLocation = resolved.isFallback;
      _showsDevice = isDevice;
    }

    // On the move the page stays, with its own place name, until the weather
    // of the new place is there. Otherwise it would go blank every kilometre.
    final isMove = isDifferent && _weatherData != null && isDevice && _showsDevice;
    if (!isMove) {
      showPlace();
      if (isDifferent) {
        _weatherData = null;
        _radarFrames = const [];
      }
    }
    notifyListeners();

    // Let the rain notification service know where we are. We don't await
    // — a slow SharedPreferences write should not delay dashboard rendering.
    if (!resolved.isFallback) {
      if (_useGps) _followDevice();
      unawaited(
        _save(
          () async => _onLocationResolved?.call(
            lat,
            lon,
            resolved.name,
            isDevice: _useGps,
          ),
        ),
      );
    }

    final forceRadar = _forceRadarRefresh;
    _forceRadarRefresh = false;

    final completer = _pendingLoad = Completer<Result<void>>();
    var hasError = false;

    _nowcastSubscription = _nowcastService
        .getNowcast(
          lat: lat,
          lon: lon,
          forceRefresh: forceRadar,
        )
        .listen(
          (nowcast) {
            // Saved weather comes first. After a failed update that is what is
            // on screen already, so the notice stays until newer weather is in.
            final isStillOld =
                updateFailed &&
                nowcast.weather.updatedAt == _weatherData?.updatedAt;
            showPlace();
            if (nowcast.frames.isNotEmpty) {
              _radarFrames = nowcast.frames;
            } else if (!nowcast.isRadarLoading && _radarFrames.isNotEmpty) {
              final nowUtc = clock.now().toUtc();
              final staleOrWrongProvider = _radarFrames.any(
                (f) =>
                    nowUtc.difference(f.issuedAt) > RadarFreshness.maxAge ||
                    !(_radarProvider?.ownsFrame(f, lat, lon) ?? true),
              );
              if (staleOrWrongProvider) {
                _radarFrames = const [];
              }
            }
            _weatherData = nowcast.weather;
            _loadFailed = isStillOld;
            _isRadarLoading = nowcast.isRadarLoading;
            if (!nowcast.isRadarLoading) {
              _isUserRefreshPending = false;
              unawaited(
                _save(() async => _onWeather?.call(nowcast.weather)),
              );
            }
            notifyListeners();

            if (!completer.isCompleted) {
              completer.complete(const Result<void>.ok(null));
            }
          },
          onError: (Object error) {
            hasError = true;
            debugPrint('Nowcast stream error: $error');
            _loadFailed = true;
            _isRadarLoading = false;
            _isUserRefreshPending = false;
            notifyListeners();
            if (!completer.isCompleted) {
              completer.complete(Result<void>.err(
                error is Exception ? error : Exception(error.toString()),
              ));
            }
          },
          onDone: () {
            // Now the weather itself tells whether it is old.
            final hadFailed = _loadFailed;
            if (!hasError) _loadFailed = false;
            if (hadFailed || _isRadarLoading || _isUserRefreshPending) {
              _isRadarLoading = false;
              _isUserRefreshPending = false;
              notifyListeners();
            }
            if (!completer.isCompleted) {
              completer.complete(const Result<void>.ok(null));
            }
          },
        );

    return completer.future;
  }

  Future<Result<List<LocationResult>>> _searchCities(String query) {
    return _locationProvider.searchLocations(query);
  }

  // ---------------------------------------------------------------------------
  // Helpers
  // ---------------------------------------------------------------------------

  Future<({double lat, double lon, String? name, bool isFallback})>
      _resolveLocation(
    LocationSelection? selection, {
    required bool askPermission,
  }) async {
    final effectiveSelection = selection ?? (!_useGps ? _manualLocation : null);
    if (effectiveSelection != null) {
      return (
        lat: effectiveSelection.lat,
        lon: effectiveSelection.lon,
        name: effectiveSelection.name,
        isFallback: false,
      );
    }

    final resolved = await _locationProvider.getCurrentLocation(
      askPermission: askPermission,
    );
    return (
      lat: resolved.lat,
      lon: resolved.lon,
      name: resolved.name,
      isFallback: resolved.isFallback,
    );
  }
}
