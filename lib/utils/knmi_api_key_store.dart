import '../data/repositories/settings_repository.dart';

/// Persists the user-provided KNMI WMS API key.
abstract final class KnmiApiKeyStore {
  KnmiApiKeyStore._();

  static final SettingsRepository _repo = SharedPreferencesSettingsRepository();

  static Future<String?> load() => _repo.getKnmiApiKey();

  static Future<void> save(String? key) => _repo.saveKnmiApiKey(key);
}
