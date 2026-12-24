import 'dart:async';
import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/services/open_meteo_api_client.dart';
import '../l10n/l10n.dart';
import '../providers/location_provider.dart';
import '../utils/result.dart';

export '../domain/models/location_models.dart';
export '../providers/location_provider.dart';

/// Device-backed implementation of [LocationProvider].
///
/// Uses the [geolocator] and [geocoding] plugins to query GPS, reverse-geocode
/// coordinates into human-readable city names, and filter out minor movements.
/// Searches places with Open-Meteo, which also finds partly typed names, tells
/// same-named places apart and works on the web.
/// Automatically falls back to default coordinates (Amsterdam) when permissions
/// are denied or disabled, and to the last place when there is no position.
///
/// Remembers the last place. A position within [placeRadiusMeters]
/// of it resolves to that place, name and coordinates both: no reverse
/// geocoding on a cold start, and the weather cached for that place is used.
class LocationService implements LocationProvider {
  LocationService({
    Geocoding? geocoding,
    SharedPreferencesAsync? prefs,
    OpenMeteoApiClient? searchClient,
  })  : _geocodingOverride = geocoding,
        _prefsOverride = prefs,
        _searchClient = searchClient ?? OpenMeteoApiClient();

  final OpenMeteoApiClient _searchClient;

  final Geocoding? _geocodingOverride;
  Geocoding get _geocoding => _geocodingOverride ?? Geocoding();

  // Created on first use: it throws where the plugin is not registered.
  final SharedPreferencesAsync? _prefsOverride;
  SharedPreferencesAsync get _prefs =>
      _prefsOverride ?? SharedPreferencesAsync();

  /// The same distance after which a moving device counts as a new place.
  static const double placeRadiusMeters = 1000.0;
  static const String _lastPlaceKey = 'location_last_place';
  ResolvedLocation? _lastPlace;

  static const double defaultFallbackLat = 52.3676;
  static const double defaultFallbackLon = 4.9041;
  static const String defaultFallbackName = 'Amsterdam';

  Position? _lastStreamPosition;

  /// A position this old still says where the user is.
  static const Duration _maxPositionAge = Duration(minutes: 30);

  @override
  Future<bool> needsPermission() async {
    try {
      return await Geolocator.checkPermission() == LocationPermission.denied;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<ResolvedLocation> getCurrentLocation({
    bool askPermission = false,
  }) async {
    try {
      final position = await getCurrentPosition(askPermission: askPermission);
      // The position stream's first fix is usually this same place: without
      // this it would trigger a second dashboard load.
      _lastStreamPosition = position;
      return await _placeAt(position.latitude, position.longitude);
    } on LocationNotAllowed {
      return _fallback;
    } catch (e) {
      debugPrint('LocationService: no position: $e');
      // The user was here last time, which beats a city they never chose.
      return _lastPlace ?? await _readLastPlace() ?? _fallback;
    }
  }

  static const _fallback = ResolvedLocation(
    lat: defaultFallbackLat,
    lon: defaultFallbackLon,
    name: defaultFallbackName,
    isFallback: true,
  );

  @override
  Stream<ResolvedLocation> getSignificantLocationUpdates({
    double minDistanceMeters = 1000.0,
  }) {
    return Geolocator.getPositionStream(
      locationSettings: LocationSettings(
        accuracy: LocationAccuracy.medium,
        distanceFilter: minDistanceMeters.round(),
      ),
    ).asyncMap((position) async {
      if (_lastStreamPosition != null) {
        final distance = Geolocator.distanceBetween(
          _lastStreamPosition!.latitude,
          _lastStreamPosition!.longitude,
          position.latitude,
          position.longitude,
        );
        if (distance < minDistanceMeters) {
          return null;
        }
      }
      _lastStreamPosition = position;
      return _placeAt(position.latitude, position.longitude);
    }).where((loc) => loc != null).cast<ResolvedLocation>();
  }

  @override
  Future<Result<List<LocationResult>>> searchLocations(String query) async {
    try {
      final response = await _searchClient.searchPlaces(
        query: query,
        language: deviceLocalizations().localeName,
      );
      // Without matches there is no `results`.
      final places = response['results'] as List? ?? const [];
      return Result.ok([
        for (final place in places.cast<Map<String, dynamic>>())
          LocationResult(
            name: place['name'] as String,
            region: [
              for (final part in [place['admin1'], place['country']])
                if (part is String && part != place['name']) part,
            ].join(', '),
            latitude: (place['latitude'] as num).toDouble(),
            longitude: (place['longitude'] as num).toDouble(),
          ),
      ]);
    } on Exception catch (e) {
      return Result.err(e);
    } catch (e) {
      return Result.err(Exception(e.toString()));
    }
  }

  Future<ResolvedLocation> _placeAt(double lat, double lon) async {
    final last = _lastPlace ??= await _readLastPlace();
    if (last != null &&
        Geolocator.distanceBetween(last.lat, last.lon, lat, lon) <
            placeRadiusMeters) {
      if (last.name != null) return last;
      // The same place, that had no name yet.
      (lat, lon) = (last.lat, last.lon);
    }
    // Also a place without a name is remembered: in a browser none has one.
    final place = ResolvedLocation(
      lat: lat,
      lon: lon,
      name: await getCityFromCoordinates(lat, lon),
    );
    _lastPlace = place;
    unawaited(_saveLastPlace(place));
    return place;
  }

  Future<ResolvedLocation?> _readLastPlace() async {
    try {
      final raw = await _prefs.getString(_lastPlaceKey);
      if (raw == null) return null;
      final map = json.decode(raw) as Map<String, dynamic>;
      return ResolvedLocation(
        lat: (map['lat'] as num).toDouble(),
        lon: (map['lon'] as num).toDouble(),
        name: map['name'] as String?,
      );
    } catch (e) {
      debugPrint('LocationService: no last place: $e');
      return null;
    }
  }

  Future<void> _saveLastPlace(ResolvedLocation place) async {
    try {
      await _prefs.setString(
        _lastPlaceKey,
        json.encode({'lat': place.lat, 'lon': place.lon, 'name': place.name}),
      );
    } catch (e) {
      debugPrint('LocationService: could not save last place: $e');
    }
  }

  /// Fetches the current position of the device.
  ///
  /// Throws [LocationNotAllowed] if permissions are denied or services are
  /// disabled, and something else if there is no position in time.
  @visibleForTesting
  Future<Position> getCurrentPosition({bool askPermission = false}) async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw const LocationNotAllowed();
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied && askPermission) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      throw const LocationNotAllowed();
    }

    final last = await _lastKnownPosition();
    if (last != null &&
        clock.now().difference(last.timestamp) < _maxPositionAge) {
      return last;
    }
    try {
      return await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.medium,
          timeLimit: Duration(seconds: 8),
        ),
      ).timeout(const Duration(seconds: 8));
    } catch (_) {
      if (last == null) rethrow;
      return last;
    }
  }

  /// The browser has no last known position: there this always throws.
  Future<Position?> _lastKnownPosition() async {
    try {
      return await Geolocator.getLastKnownPosition();
    } catch (_) {
      return null;
    }
  }

  static double _round(double degrees) => (degrees * 100).round() / 100;

  /// Translates coordinates into a city name.
  @visibleForTesting
  Future<String?> getCityFromCoordinates(double lat, double lon) async {
    try {
      final List<Placemark> placemarks = await _geocoding
          // About 1 km: Apple or Google needs no exact position for this.
          .placemarkFromCoordinates(_round(lat), _round(lon))
          .timeout(const Duration(seconds: 2));
      if (placemarks.isNotEmpty) {
        final place = placemarks.first;
        return place.locality ??
            place.subAdministrativeArea ??
            place.administrativeArea;
      }
    } catch (_) {
      // Ignore geocoding errors, just return null
    }
    return null;
  }
}

/// The user or the system does not let the app see the location.
class LocationNotAllowed implements Exception {
  const LocationNotAllowed();
}
