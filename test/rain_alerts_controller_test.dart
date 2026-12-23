import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_weather/controllers/rain_alerts_controller.dart';
import 'package:flutter_weather/services/rain_check_runner.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'support/fakes.dart';

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  test('a new user gets an offer, not the system question', () async {
    final platform = FakeAlertsPlatform();
    final alerts = RainAlertsController(platform);
    await alerts.load();
    expect(alerts.status, RainAlertsStatus.offered);
    expect(platform.asked, 0);
    expect(platform.started, isFalse);

    platform.answer = true;
    await alerts.turnOn();
    expect(alerts.status, RainAlertsStatus.on);
    expect(platform.asked, 1);
    expect(platform.started, isTrue);
  });

  test('someone who allowed notifications before keeps the alerts', () async {
    // An earlier version saved a place at each start.
    await RainCheckRunner.saveLocation(52, 5);
    final platform = FakeAlertsPlatform()..allowed = true;
    final alerts = RainAlertsController(platform);
    await alerts.load();
    expect(alerts.status, RainAlertsStatus.on);
    expect(platform.started, isTrue);
    expect(platform.asked, 0);
  });

  test('allowed without a question, as on Android 12, is no choice', () async {
    final platform = FakeAlertsPlatform()..allowed = true;
    for (var start = 0; start < 2; start++) {
      final alerts = RainAlertsController(platform);
      await alerts.load();
      await alerts.showPlace(52, 5, 'Utrecht', isDevice: true);
      expect(alerts.status, RainAlertsStatus.offered);
      expect(platform.started, isFalse);
    }
  });

  test('declining is remembered', () async {
    final platform = FakeAlertsPlatform();
    await RainAlertsController(platform).turnOff();
    final next = RainAlertsController(platform);
    await next.load();
    expect(next.status, RainAlertsStatus.off);
    expect(await RainCheckRunner.alertsEnabled(), isFalse);
  });

  test('wanted but refused by the system is blocked until allowed', () async {
    final platform = FakeAlertsPlatform();
    final alerts = RainAlertsController(platform);
    await alerts.turnOn();
    expect(alerts.status, RainAlertsStatus.blocked);
    expect(platform.started, isFalse);

    // Allowed in the system settings; the app reads it again on resume.
    platform.allowed = true;
    await alerts.load();
    expect(alerts.status, RainAlertsStatus.on);
  });

  test('nothing is offered where notifications do not exist', () async {
    final alerts = RainAlertsController(FakeAlertsPlatform(isSupported: false));
    await alerts.load();
    expect(alerts.status, RainAlertsStatus.unavailable);
  });

  group('the place of the alerts', () {
    Future<String?> saved() async =>
        (await RainCheckRunner.readLocation())?.name;

    Future<RainAlertsController> alertsOn() async {
      final alerts = RainAlertsController(FakeAlertsPlatform()..answer = true);
      await alerts.load();
      return alerts;
    }

    test('follows the device, not a look at another city', () async {
      final alerts = await alertsOn();
      await alerts.showPlace(52, 5, 'Utrecht', isDevice: true);
      await alerts.turnOn();
      await alerts.showPlace(53, 6, 'Groningen', isDevice: false);
      expect(await saved(), 'Utrecht');
      expect(alerts.otherPlace?.name, 'Groningen');
      await alerts.showPlace(51, 4, 'Rotterdam', isDevice: true);
      expect(await saved(), 'Rotterdam');
      expect(alerts.otherPlace, isNull);
    });

    test('stays at a city the user chose for it', () async {
      final alerts = await alertsOn();
      await alerts.showPlace(52, 5, 'Utrecht', isDevice: true);
      await alerts.turnOn();
      await alerts.showPlace(53, 6, 'Groningen', isDevice: false);
      await alerts.moveHere();
      await alerts.showPlace(52, 5, 'Utrecht', isDevice: true);
      expect(await saved(), 'Groningen');
      expect(alerts.place?.name, 'Groningen');
    });
  });
}
