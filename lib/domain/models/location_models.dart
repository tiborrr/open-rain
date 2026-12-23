import 'package:flutter/foundation.dart';

/// Resolved geographic point for weather dashboard and radar mapping.
@immutable
class ResolvedLocation {
  const ResolvedLocation({
    required this.lat,
    required this.lon,
    required this.name,
    this.isFallback = false,
  });

  final double lat;
  final double lon;

  /// The place name, or `null` when the coordinates have none. The UI shows
  /// a translated "Current Location" then.
  final String? name;

  /// True when the device location was unavailable and this is the default
  /// city. The UI marks the name as a default.
  final bool isFallback;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ResolvedLocation &&
          runtimeType == other.runtimeType &&
          lat == other.lat &&
          lon == other.lon &&
          name == other.name &&
          isFallback == other.isFallback;

  @override
  int get hashCode => Object.hash(lat, lon, name, isFallback);

  @override
  String toString() =>
      'ResolvedLocation(lat: $lat, lon: $lon, name: $name, isFallback: $isFallback)';
}

/// Search result representing a candidate city or address.
@immutable
class LocationResult {
  const LocationResult({
    required this.name,
    required this.latitude,
    required this.longitude,
    this.region,
  });

  final String name;

  /// Province and country, to tell places with the same name apart.
  final String? region;
  final double latitude;
  final double longitude;

  double get lat => latitude;
  double get lon => longitude;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LocationResult &&
          runtimeType == other.runtimeType &&
          name == other.name &&
          region == other.region &&
          latitude == other.latitude &&
          longitude == other.longitude;

  @override
  int get hashCode => Object.hash(name, region, latitude, longitude);

  Map<String, dynamic> toJson() => {
        'name': name,
        'region': region,
        'lat': latitude,
        'lon': longitude,
      };

  /// Reads [toJson]'s format; `null` when [json] is not that.
  static LocationResult? fromJson(Object? json) => switch (json) {
        {
          'name': final String name,
          'lat': final num lat,
          'lon': final num lon,
        } =>
          LocationResult(
            name: name,
            region: json['region'] as String?,
            latitude: lat.toDouble(),
            longitude: lon.toDouble(),
          ),
        _ => null,
      };

  @override
  String toString() =>
      'LocationResult(name: $name, latitude: $latitude, longitude: $longitude)';
}
