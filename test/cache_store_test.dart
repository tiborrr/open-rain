import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_weather/utils/cache_store.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  group('CacheStore.getOrFetch', () {
    test('calls fetch on cold cache and stores result', () async {
      final store = CacheStore();
      var calls = 0;
      final value = await store.getOrFetch(
        key: 'k',
        expiresAt: DateTime.now().add(const Duration(hours: 1)),
        fetch: () async {
          calls++;
          return {'a': 1};
        },
      );
      expect(value, {'a': 1});
      expect(calls, 1);

      final value2 = await store.getOrFetch(
        key: 'k',
        expiresAt: DateTime.now().add(const Duration(hours: 1)),
        fetch: () async {
          calls++;
          return {'a': 2};
        },
      );
      expect(value2, {'a': 1}); // served from cache
      expect(calls, 1);
    });

    test('refetches once expired', () async {
      final store = CacheStore();
      await store.getOrFetch(
        key: 'k',
        expiresAt: DateTime.now().subtract(const Duration(seconds: 1)),
        fetch: () async => 'first',
      );
      final value = await store.getOrFetch(
        key: 'k',
        expiresAt: DateTime.now().add(const Duration(hours: 1)),
        fetch: () async => 'second',
      );
      expect(value, 'second');
    });

    test('returns stale value on fetch error', () async {
      final store = CacheStore();
      await store.getOrFetch(
        key: 'k',
        expiresAt: DateTime.now().add(const Duration(hours: 1)),
        fetch: () async => 'ok',
      );

      // Force a re-fetch by writing an expired entry, then have fetch throw.
      await store.write(
        'k',
        'ok',
        DateTime.now().subtract(const Duration(seconds: 1)),
      );

      final value = await store.getOrFetch(
        key: 'k',
        expiresAt: DateTime.now().add(const Duration(hours: 1)),
        fetch: () async => throw Exception('network down'),
      );
      expect(value, 'ok');
    });

    test('tells that a value is old because fetching failed', () async {
      final store = CacheStore();
      final before = DateTime.now();
      await store.write('k', 'old', before.add(const Duration(hours: 1)));
      final value = await store.getOrFetchDated(
        key: 'k',
        expiresAt: before.add(const Duration(hours: 1)),
        fetch: () async => throw Exception('network down'),
        forceRefresh: true,
      );
      expect(value.data, 'old');
      expect(value.fetchFailed, isTrue);
      expect(value.savedAt.isBefore(before), isFalse);
    });

    test('rethrows when there is no stale value', () async {
      final store = CacheStore();
      expect(
        () => store.getOrFetch(
          key: 'cold',
          expiresAt: DateTime.now().add(const Duration(hours: 1)),
          fetch: () async => throw Exception('boom'),
        ),
        throwsA(isA<Exception>()),
      );
    });
  });

  test('readStaleDated returns an expired value with its age', () async {
    final store = CacheStore();
    await store.write(
      'k',
      {'cached': true},
      DateTime.now().subtract(const Duration(minutes: 5)),
    );
    expect(await store.read('k'), isNull);
    final stale = await store.readStaleDated('k');
    expect(stale!.data, {'cached': true});
    expect(DateTime.now().difference(stale.savedAt).inMinutes, 0);
  });

  test('prune removes old entries and nothing else', () async {
    final store = CacheStore();
    final prefs = SharedPreferencesAsync();
    await store.write('recent', 1, DateTime.now());
    await prefs.setString(
      'old',
      json.encode({
        'data': 1,
        'expiresAt': '2020-01-01T00:00:00',
        'savedAt': '2020-01-01T00:00:00',
      }),
    );
    await prefs.setString('knmi_wms_api_key', 'secret');
    await prefs.setBool('rain_alerts_enabled', true);
    await store.prune();
    expect(
      await prefs.getKeys(),
      {'recent', 'knmi_wms_api_key', 'rain_alerts_enabled'},
    );
  });

  group('CacheExpiration.alignedNext', () {
    test('returns a strictly future moment', () {
      final exp = CacheExpiration.alignedNext(15, 2);
      expect(exp.isAfter(DateTime.now()), isTrue);
    });
  });
}
