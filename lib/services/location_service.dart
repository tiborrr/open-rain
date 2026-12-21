import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../providers/location_provider.dart';
import '../utils/result.dart';

export '../models/location_models.dart';
export '../providers/location_provider.dart';

/// Device-backed implementation of [LocationProvider].
///
/// Uses the [geolocator] and [geocoding] plugins to query GPS, reverse-geocode
/// coordinates into human-readable city names, and filter out minor movements.
/// Automatically falls back to default coordinates (Amsterdam) when permissions
/// are denied or disabled.
///
/// Remembers the last place it named. A position within [placeRadiusMeters]
/// of it resolves to that place, name and coordinates both: no reverse
/// geocoding on a cold start, and the weather cached for that place is used.
class LocationService implements LocationProvider {
  LocationService({Geocoding? geocoding, SharedPreferencesAsync? prefs})
      : _geocodingOverride = geocoding,
        _prefsOverride = prefs;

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
  static const String defaultFallbackName = 'Amsterdam (Default)';
  static const String defaultFallbackWarning =
      'Location disabled. Using Amsterdam as default. '
      'Enable location in System Settings for your local weather.';

  Position? _lastStreamPosition;

  @override
  Future<ResolvedLocation> getCurrentLocation() async {
    try {
      final position = await getCurrentPosition();
      // The position stream's first fix is usually this same place: without
      // this it would trigger a second dashboard load.
      _lastStreamPosition = position;
      return await _placeAt(position.latitude, position.longitude);
    } catch (_) {
      return const ResolvedLocation(
        lat: defaultFallbackLat,
        lon: defaultFallbackLon,
        name: defaultFallbackName,
        isFallback: true,
        fallbackMessage: defaultFallbackWarning,
      );
    }
  }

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
      final List<Location> locations =
          await _geocoding.locationFromAddress(query);
      final List<LocationResult> results = [];

      for (final loc in locations) {
        final city = await getCityFromCoordinates(loc.latitude, loc.longitude);
        results.add(LocationResult(
          name: city ?? query,
          latitude: loc.latitude,
          longitude: loc.longitude,
        ));
      }
      return Result.ok(results);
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
      return last;
    }
    final city = await getCityFromCoordinates(lat, lon);
    if (city == null) {
      return ResolvedLocation(lat: lat, lon: lon, name: 'Current Location');
    }
    final place = ResolvedLocation(lat: lat, lon: lon, name: city);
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
        name: map['name'] as String,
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
  /// Throws an exception if permissions are denied or services are disabled.
  @visibleForTesting
  Future<Position> getCurrentPosition() async {
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      throw Exception('Location services are disabled.');
    }

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        throw Exception('Location permissions are denied.');
      }
    }

    if (permission == LocationPermission.deniedForever) {
      throw Exception('Location permissions are permanently denied.');
    }

    final lastPosition = await Geolocator.getLastKnownPosition();
    if (lastPosition != null) {
      return lastPosition;
    }

    return await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.medium,
        timeLimit: Duration(seconds: 3),
      ),
    ).timeout(const Duration(seconds: 3));
  }

  /// Translates coordinates into a city name.
  @visibleForTesting
  Future<String?> getCityFromCoordinates(double lat, double lon) async {
    try {
      final List<Placemark> placemarks = await _geocoding
          .placemarkFromCoordinates(lat, lon)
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
