import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_weather/controllers/app_update_controller.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// What Google Play answers.
  late Object? answer;
  late int asked;
  late DateTime now;

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    answer = 1060;
    asked = 0;
    now = DateTime.utc(2027, 1, 2, 12);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(AppUpdateController.channel, (call) async {
          asked++;
          if (answer case final Exception error) throw error;
          return answer;
        });
  });

  Future<void> check(AppUpdateController update) =>
      withClock(Clock(() => now), update.check);

  test('offers the version that Google Play has', () async {
    final update = AppUpdateController();
    await check(update);
    expect(update.offered, 1060);
  });

  test('offers nothing when the app is up to date', () async {
    answer = null;
    final update = AppUpdateController();
    await check(update);
    expect(update.offered, isNull);
  });

  test('offers nothing when the app did not come from Google Play', () async {
    answer = PlatformException(code: 'app_update');
    final update = AppUpdateController();
    await check(update);
    expect(update.offered, isNull);
  });

  test('asks at most once an hour', () async {
    final update = AppUpdateController();
    await check(update);
    now = now.add(const Duration(minutes: 59));
    await check(update);
    expect(asked, 1);
    now = now.add(const Duration(minutes: 1));
    await check(update);
    expect(asked, 2);
  });

  test('a dismissed version stays away, also after a restart', () async {
    final update = AppUpdateController();
    await check(update);
    await update.dismiss();
    expect(update.offered, isNull);

    final restarted = AppUpdateController();
    await check(restarted);
    expect(restarted.offered, isNull);

    answer = 1061;
    now = now.add(const Duration(hours: 1));
    await check(restarted);
    expect(restarted.offered, 1061);
  });

  test('only asks on Android', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await check(AppUpdateController());
    expect(asked, 0);
  });
}
