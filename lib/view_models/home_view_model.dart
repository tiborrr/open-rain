import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/repositories/settings_repository.dart';
import '../models/precipitation_nowcast.dart';
import '../models/radar_frame.dart';
import '../models/weather_models.dart';
import '../providers/location_provider.dart';
import '../providers/radar_provider.dart';
import '../services/knmi_service.dart';
import '../services/precipitation_nowcast_service.dart';
import '../utils/command.dart';
import '../utils/result.dart';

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
    required PrecipitationNowcastService nowcastService,
    required LocationProvider locationProvider,
    SettingsRepository? settingsRepository,
    RadarProvider? radarProvider,
    Future<void> Function(double lat, double lon)? onLocationResolved,
  })  : _nowcastService = nowcastService,
        _locationProvider = locationProvider,
        _settingsRepository = settingsRepository ?? SharedPreferencesSettingsRepository(),
        _radarProvider = radarProvider,
        _onLocationResolved = onLocationResolved {
    loadDashboard = Command1<void, LocationSelection?>(_loadDashboard);
    searchCities = Command1<List<LocationResult>, String>(_searchCities);
    updateKnmiApiKey = Command1<void, String?>(_updateKnmiApiKey);
    _initLocationListener();
    _loadInitialSettings();
  }

  final PrecipitationNowcastService _nowcastService;
  final LocationProvider _locationProvider;
  final SettingsRepository _settingsRepository;
  final RadarProvider? _radarProvider;
  String? _knmiApiKey;

  /// Optional callback fired whenever the dashboard has resolved a
  /// concrete (lat, lon). The rain notification service subscribes to this
  /// so the background task always has a recent coordinate to query.
  final Future<void> Function(double lat, double lon)? _onLocationResolved;

  StreamSubscription<ResolvedLocation>? _locationSubscription;
  StreamSubscription<PrecipitationNowcast>? _nowcastSubscription;
  bool _useGps = true;
  LocationSelection? _manualLocation;

  /// Set by [refresh] so the *next* dashboard load bypasses the radar cache.
  /// Consumed (and cleared) inside [_loadDashboard] to avoid sticky forced
  /// refreshes on subsequent background polls.
  bool _forceRadarRefresh = false;

  WeatherData? _weatherData;
  List<RadarFrame> _radarFrames = const [];
  String? _currentLocationName;
  bool _usingFallbackLocation = false;
  bool _isResolvingLocation = false;
  bool _isRadarLoading = false;
  bool _isUserRefreshPending = false;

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
  WeatherData? get weatherData => _weatherData;
  List<RadarFrame> get radarFrames => _radarFrames;
  /// `null` when the place has no name: the UI shows "Current Location".
  String? get currentLocationName => _currentLocationName;
  String? get knmiApiKey => _knmiApiKey;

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
    _manualLocation = null;
    _currentLocationName = null;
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

  void _initLocationListener() {
    _locationSubscription = _locationProvider
        .getSignificantLocationUpdates()
        .listen(
      (location) {
        if (!_useGps || loadDashboard.running) return;
        loadDashboard.execute(
          LocationSelection(
            lat: location.lat,
            lon: location.lon,
            name: location.name,
          ),
        );
      },
      onError: (Object error) {
        debugPrint('Location stream error: $error');
      },
    );
  }

  @override
  void dispose() {
    _locationSubscription?.cancel();
    _nowcastSubscription?.cancel();
    loadDashboard.dispose();
    searchCities.dispose();
    updateKnmiApiKey.dispose();
    super.dispose();
  }

  Future<void> _loadInitialSettings() async {
    _knmiApiKey = await _settingsRepository.getKnmiApiKey();
    notifyListeners();
  }

  Future<Result<void>> _updateKnmiApiKey(String? key) async {
    try {
      await _settingsRepository.saveKnmiApiKey(key);
      _knmiApiKey = (key == null || key.trim().isEmpty) ? null : key.trim();
      final radar = _radarProvider;
      if (radar is KNMIService) {
        radar.setWmsApiKey(_knmiApiKey);
      }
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
    _isRadarLoading = true;
    final needsGps = selection == null && (_useGps || _manualLocation == null);
    if (needsGps) {
      _isResolvingLocation = true;
    }
    final existingSubscription = _nowcastSubscription;
    _nowcastSubscription = null;
    if (existingSubscription != null) {
      await existingSubscription.cancel();
    }

    final ({double lat, double lon, String? name, bool isFallback}) resolved;
    try {
      resolved = await _resolveLocation(selection);
    } finally {
      _isResolvingLocation = false;
    }
    final lat = resolved.lat;
    final lon = resolved.lon;

    final isDifferent = _weatherData == null ||
        _weatherData!.current.lat != lat ||
        _weatherData!.current.lon != lon;

    _currentLocationName = resolved.name;
    _usingFallbackLocation = resolved.isFallback;
    if (isDifferent) {
      _weatherData = null;
      _radarFrames = const [];
    }
    notifyListeners();

    // Let the rain notification service know where we are. We don't await
    // — a slow SharedPreferences write should not delay dashboard rendering.
    unawaited(_onLocationResolved?.call(lat, lon) ?? Future<void>.value());

    final forceRadar = _forceRadarRefresh;
    _forceRadarRefresh = false;

    final completer = Completer<Result<void>>();

    _nowcastSubscription = _nowcastService
        .getNowcast(
          lat: lat,
          lon: lon,
          forceRefresh: forceRadar,
        )
        .listen(
          (nowcast) {
            if (nowcast.frames.isNotEmpty) {
              _radarFrames = nowcast.frames;
            }
            _weatherData = nowcast.weather;
            _isRadarLoading = nowcast.isRadarLoading;
            if (!nowcast.isRadarLoading) {
              _isUserRefreshPending = false;
            }
            notifyListeners();

            if (!completer.isCompleted) {
              completer.complete(const Result<void>.ok(null));
            }
          },
          onError: (Object error) {
            debugPrint('Nowcast stream error: $error');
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
            if (_isRadarLoading || _isUserRefreshPending) {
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
    LocationSelection? selection,
  ) async {
    final effectiveSelection = selection ?? (!_useGps ? _manualLocation : null);
    if (effectiveSelection != null) {
      return (
        lat: effectiveSelection.lat,
        lon: effectiveSelection.lon,
        name: effectiveSelection.name,
        isFallback: false,
      );
    }

    final resolved = await _locationProvider.getCurrentLocation();
    return (
      lat: resolved.lat,
      lon: resolved.lon,
      name: resolved.name,
      isFallback: resolved.isFallback,
    );
  }
}
