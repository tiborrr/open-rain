import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_weather/data/repositories/settings_repository.dart';
import 'package:flutter_weather/domain/models/dashboard_layout.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  group('SharedPreferencesSettingsRepository', () {
    test('loads null initially', () async {
      final repo = SharedPreferencesSettingsRepository();
      final key = await repo.getKnmiApiKey();
      expect(key, isNull);
    });

    test('saves and loads valid API key', () async {
      final repo = SharedPreferencesSettingsRepository();
      await repo.saveKnmiApiKey('my-secret-key');

      final key = await repo.getKnmiApiKey();
      expect(key, 'my-secret-key');
    });

    test('clears API key on empty or null string', () async {
      final repo = SharedPreferencesSettingsRepository();
      await repo.saveKnmiApiKey('initial-key');
      expect(await repo.getKnmiApiKey(), 'initial-key');

      await repo.saveKnmiApiKey('');
      expect(await repo.getKnmiApiKey(), isNull);

      await repo.saveKnmiApiKey('  ');
      expect(await repo.getKnmiApiKey(), isNull);

      await repo.saveKnmiApiKey(null);
      expect(await repo.getKnmiApiKey(), isNull);
    });

    test('keeps what the dashboard shows, and in what order', () async {
      final repo = SharedPreferencesSettingsRepository();
      expect(await repo.getDashboardLayout(), const DashboardLayout());

      final layout = const DashboardLayout()
          .moved(0, 3)
          .withVisible(DashboardSection.sun, visible: false);
      await repo.saveDashboardLayout(layout);
      expect(await repo.getDashboardLayout(), layout);

      await repo.saveDashboardLayout(const DashboardLayout());
      expect(await repo.getDashboardLayout(), const DashboardLayout());
    });
  });
}
