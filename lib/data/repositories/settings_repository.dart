import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/models/dashboard_layout.dart';
import '../../domain/models/location_models.dart';

/// Repository interface for user preferences and app settings.
abstract class SettingsRepository {
  Future<String?> getKnmiApiKey();
  Future<void> saveKnmiApiKey(String? key);

  /// The place the user picked, or `null` for the device location.
  Future<LocationResult?> getSelectedPlace();
  Future<void> saveSelectedPlace(LocationResult? place);

  /// Places the user picked before, newest first.
  Future<List<LocationResult>> getRecentPlaces();
  Future<void> saveRecentPlaces(List<LocationResult> places);

  /// Fahrenheit, mph and inches instead of Celsius, km/h and mm, or `null` when
  /// the user did not choose.
  Future<bool?> getUseImperialUnits();
  Future<void> saveUseImperialUnits(bool useImperial);

  /// The parts of the dashboard that the user wants to see, in their order.
  Future<DashboardLayout> getDashboardLayout();
  Future<void> saveDashboardLayout(DashboardLayout layout);
}

/// [SettingsRepository] backed by [SharedPreferencesAsync].
class SharedPreferencesSettingsRepository implements SettingsRepository {
  SharedPreferencesSettingsRepository({SharedPreferencesAsync? prefs})
      : _injected = prefs;

  final SharedPreferencesAsync? _injected;
  SharedPreferencesAsync? _cached;
  SharedPreferencesAsync get _prefs =>
      _injected ?? (_cached ??= SharedPreferencesAsync());

  static const String _knmiKey = 'knmi_wms_api_key';
  static const String _selectedPlaceKey = 'selected_place';
  static const String _recentPlacesKey = 'recent_places';
  static const String _imperialUnitsKey = 'use_imperial_units';
  static const String _dashboardLayoutKey = 'dashboard_layout';

  @override
  Future<DashboardLayout> getDashboardLayout() async =>
      DashboardLayout.fromJson(await _readJson(_dashboardLayoutKey));

  /// Who has the order that everybody starts with also gets its changes.
  @override
  Future<void> saveDashboardLayout(DashboardLayout layout) => layout.isDefault
      ? _prefs.remove(_dashboardLayoutKey)
      : _prefs.setString(_dashboardLayoutKey, json.encode(layout.toJson()));

  @override
  Future<bool?> getUseImperialUnits() async {
    try {
      return await _prefs.getBool(_imperialUnitsKey);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> saveUseImperialUnits(bool useImperial) =>
      _prefs.setBool(_imperialUnitsKey, useImperial);

  @override
  Future<LocationResult?> getSelectedPlace() async =>
      LocationResult.fromJson(await _readJson(_selectedPlaceKey));

  @override
  Future<void> saveSelectedPlace(LocationResult? place) => place == null
      ? _prefs.remove(_selectedPlaceKey)
      : _prefs.setString(_selectedPlaceKey, json.encode(place.toJson()));

  @override
  Future<List<LocationResult>> getRecentPlaces() async => [
        if (await _readJson(_recentPlacesKey) case final List<dynamic> places)
          for (final place in places) ?LocationResult.fromJson(place),
      ];

  @override
  Future<void> saveRecentPlaces(List<LocationResult> places) =>
      _prefs.setString(
        _recentPlacesKey,
        json.encode([for (final place in places) place.toJson()]),
      );

  Future<Object?> _readJson(String key) async {
    try {
      final raw = await _prefs.getString(key);
      return raw == null ? null : json.decode(raw);
    } catch (e) {
      debugPrint('Settings: could not read $key: $e');
      return null;
    }
  }

  @override
  Future<String?> getKnmiApiKey() async {
    try {
      final raw = await _prefs.getString(_knmiKey);
      final trimmed = raw?.trim();
      if (trimmed == null || trimmed.isEmpty) return null;
      return trimmed;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> saveKnmiApiKey(String? key) async {
    final trimmed = key?.trim();
    if (trimmed == null || trimmed.isEmpty) {
      await _prefs.remove(_knmiKey);
      return;
    }
    await _prefs.setString(_knmiKey, trimmed);
  }
}
