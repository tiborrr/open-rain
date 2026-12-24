import 'dart:async';
import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Lightweight JSON cache backed by [SharedPreferencesAsync].
///
/// Gives every data source the same stale-on-error fallback contract:
///
/// 1. If a non-expired value is cached → return it without calling [fetch].
/// 2. Otherwise call [fetch], store its non-null result with [expiresAt],
///    and return it.
/// 3. If [fetch] throws *and* a (possibly stale) cached value exists, return
///    the cached value instead of letting the exception escape.
///
/// Storage format: one key per cache entry, containing a JSON envelope with
/// both the data and the expiration. This replaces the previous two-key
/// layout (`<key>_data` + `<key>_expiration`) so reads and writes are a
/// single round-trip.
///
/// Use [CacheExpiration.alignedNext] to compute a wall-clock-aligned
/// expiration matching the upstream API's update cadence (e.g. KNMI's
/// 5-minute radar tile renewal), so multiple devices/processes converge on
/// the same refresh moment instead of drifting per-session.
class CacheStore {
  CacheStore({SharedPreferencesAsync? prefs}) : _injected = prefs;

  final SharedPreferencesAsync? _injected;

  // Lazily resolved: `SharedPreferencesAsync()` throws unless the platform
  // instance has been registered, so creating it in the constructor would
  // force every call site (incl. widget tests that never hit the cache) to
  // set up the plugin mock up front. Defer until the first real read/write.
  SharedPreferencesAsync? _cached;
  SharedPreferencesAsync get _prefs =>
      _injected ?? (_cached ??= SharedPreferencesAsync());

  /// Read [key] if present and not yet expired.
  Future<dynamic> read(String key) async {
    final entry = await _readEntry(key);
    if (entry == null || !entry.isFresh) return null;
    return entry.data;
  }

  /// Write [value] under [key] with [expiresAt] expiration.
  Future<void> write(String key, dynamic value, DateTime expiresAt) {
    return _prefs.setString(
      key,
      json.encode(
        _CacheEntry(
          data: value,
          expiresAt: expiresAt,
          savedAt: clock.now(),
        ).toJson(),
      ),
    );
  }

  /// Read [key] if fresh, otherwise call [fetch], cache the non-null result,
  /// and return it. On [fetch] failure with a stale cached value, return the
  /// stale value instead of throwing.
  ///
  /// Pass [forceRefresh]=true to skip the fresh-cache shortcut and always go
  /// to [fetch]. The stale-on-error fallback still applies so a forced
  /// refresh that fails will not erase existing data.
  Future<dynamic> getOrFetch({
    required String key,
    required Future<dynamic> Function() fetch,
    required DateTime expiresAt,
    bool forceRefresh = false,
  }) async =>
      (await getOrFetchDated(
        key: key,
        fetch: fetch,
        expiresAt: expiresAt,
        forceRefresh: forceRefresh,
      )).data;

  /// Like [getOrFetch], but also tells how old the value is and whether the
  /// fetch failed, so the UI can say so.
  Future<CachedValue> getOrFetchDated({
    required String key,
    required Future<dynamic> Function() fetch,
    required DateTime expiresAt,
    bool forceRefresh = false,
  }) async {
    final entry = await _readEntry(key);
    if (!forceRefresh && entry != null && entry.isFresh) {
      return CachedValue(entry.data, savedAt: entry.savedAt);
    }

    final dynamic value;
    try {
      value = await fetch();
    } catch (_) {
      if (entry == null) rethrow;
      return CachedValue(
        entry.data,
        savedAt: entry.savedAt,
        fetchFailed: true,
      );
    }
    if (value != null) await write(key, value, expiresAt);
    return CachedValue(value, savedAt: clock.now());
  }

  /// Drop the entry at [key]. Used when a caller decides the cached payload
  /// is semantically stale (e.g. radar frames older than their usable
  /// window) even though the expiration has not yet elapsed.
  Future<void> invalidate(String key) => _prefs.remove(key);

  /// Read cached [key] with its age if present, even if expired.
  Future<CachedValue?> readStaleDated(String key) async {
    final entry = await _readEntry(key);
    if (entry == null) return null;
    return CachedValue(entry.data, savedAt: entry.savedAt);
  }

  /// Removes entries that are older than [maxAge], such as for places the
  /// user no longer looks at. Leaves everything that is no cache entry alone.
  Future<void> prune({Duration maxAge = const Duration(days: 7)}) async {
    final oldest = clock.now().subtract(maxAge);
    for (final MapEntry(:key, :value) in (await _prefs.getAll()).entries) {
      if (value is! String) continue;
      final entry = _CacheEntry.tryDecode(value);
      if (entry != null && entry.savedAt.isBefore(oldest)) {
        await _prefs.remove(key);
      }
    }
  }

  Future<_CacheEntry?> _readEntry(String key) async {
    final raw = await _prefs.getString(key);
    if (raw == null) return null;
    return _CacheEntry.tryDecode(raw);
  }
}

/// A value from [CacheStore] and how current it is.
class CachedValue {
  const CachedValue(this.data, {required this.savedAt, this.fetchFailed = false});

  final dynamic data;

  /// When [data] came from the network.
  final DateTime savedAt;

  /// True when fetching a newer value failed and [data] is the old one.
  final bool fetchFailed;
}

/// Expiration helpers for [CacheStore].
abstract final class CacheExpiration {
  CacheExpiration._();

  /// Returns the next wall-clock instant that is a multiple of
  /// [intervalMinutes] minutes plus [delayMinutes], strictly after now.
  ///
  /// Used to align multiple clients with an upstream API's refresh cadence.
  static DateTime alignedNext(int intervalMinutes, int delayMinutes) {
    final now = clock.now();
    final totalMinutes =
        now.millisecondsSinceEpoch ~/ Duration.millisecondsPerMinute;
    final shifted = totalMinutes - delayMinutes;
    final currentAligned = (shifted ~/ intervalMinutes) * intervalMinutes;
    final nextAligned = currentAligned + intervalMinutes;
    final expirationMinutes = nextAligned + delayMinutes;
    return DateTime.fromMillisecondsSinceEpoch(
      expirationMinutes * Duration.millisecondsPerMinute,
    );
  }
}

class _CacheEntry {
  const _CacheEntry({
    required this.data,
    required this.expiresAt,
    required this.savedAt,
  });

  final dynamic data;
  final DateTime expiresAt;
  final DateTime savedAt;

  bool get isFresh => clock.now().isBefore(expiresAt);

  Map<String, dynamic> toJson() => {
        'data': data,
        'expiresAt': expiresAt.toIso8601String(),
        'savedAt': savedAt.toIso8601String(),
      };

  static _CacheEntry? tryDecode(String raw) {
    try {
      final m = json.decode(raw);
      if (m is! Map<String, dynamic>) return null;
      final exp = DateTime.tryParse(m['expiresAt'] as String? ?? '');
      // Entries from before version 1.13 have no age: fetch those again.
      final saved = DateTime.tryParse(m['savedAt'] as String? ?? '');
      if (exp == null || saved == null) return null;
      return _CacheEntry(data: m['data'], expiresAt: exp, savedAt: saved);
    } catch (_) {
      return null;
    }
  }
}
