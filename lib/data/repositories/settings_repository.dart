import 'package:shared_preferences/shared_preferences.dart';

/// Repository interface for user preferences and app settings.
abstract class SettingsRepository {
  Future<String?> getKnmiApiKey();
  Future<void> saveKnmiApiKey(String? key);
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
