import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_weather/utils/cache_store.dart';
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

  group('CacheStore.streamOrFetch and readStale', () {
    test('readStale returns expired value', () async {
      final store = CacheStore();
      await store.write(
        'expired_k',
        {'cached': true},
        DateTime.now().subtract(const Duration(minutes: 5)),
      );

      final stale = await store.readStale('expired_k');
      expect(stale, {'cached': true});

      final fresh = await store.read('expired_k');
      expect(fresh, isNull);
    });

    test('streamOrFetch yields stale then fresh when expired', () async {
      final store = CacheStore();
      await store.write(
        'k_swr',
        'stale_val',
        DateTime.now().subtract(const Duration(minutes: 5)),
      );

      final emissions = await store.streamOrFetch(
        key: 'k_swr',
        expiresAt: DateTime.now().add(const Duration(hours: 1)),
        fetch: () async => 'fresh_val',
      ).toList();

      expect(emissions, ['stale_val', 'fresh_val']);
    });

    test('streamOrFetch yields only fresh cache when not expired', () async {
      final store = CacheStore();
      await store.write(
        'k_fresh',
        'fresh_val',
        DateTime.now().add(const Duration(hours: 1)),
      );

      var fetchCalled = false;
      final emissions = await store.streamOrFetch(
        key: 'k_fresh',
        expiresAt: DateTime.now().add(const Duration(hours: 1)),
        fetch: () async {
          fetchCalled = true;
          return 'network_val';
        },
      ).toList();

      expect(emissions, ['fresh_val']);
      expect(fetchCalled, isFalse);
    });

    test('streamOrFetch yields stale and fresh when forceRefresh is true', () async {
      final store = CacheStore();
      await store.write(
        'k_forced',
        'stale_val',
        DateTime.now().add(const Duration(hours: 1)),
      );

      final emissions = await store.streamOrFetch(
        key: 'k_forced',
        expiresAt: DateTime.now().add(const Duration(hours: 1)),
        fetch: () async => 'forced_fresh_val',
        forceRefresh: true,
      ).toList();

      expect(emissions, ['stale_val', 'forced_fresh_val']);
    });
  });

  group('CacheExpiration.alignedNext', () {
    test('returns a strictly future moment', () {
      final exp = CacheExpiration.alignedNext(15, 2);
      expect(exp.isAfter(DateTime.now()), isTrue);
    });
  });
}
