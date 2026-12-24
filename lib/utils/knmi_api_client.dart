import 'dart:async';
import 'dart:collection';
import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../constants/knmi_radar_constants.dart';

/// Sealed result type for KNMI API responses.
/// Callers never need to inspect status codes or catch exceptions.
sealed class KnmiResult {}

class KnmiSuccess extends KnmiResult {
  final http.Response response;
  KnmiSuccess(this.response);
}

class KnmiQuotaExceeded extends KnmiResult {
  final DateTime retryAfter;
  KnmiQuotaExceeded(this.retryAfter);
}

class KnmiError extends KnmiResult {
  final int statusCode;
  final String body;
  KnmiError(this.statusCode, this.body);
}

/// A self-contained HTTP client for the KNMI WMS API that enforces:
///
/// - **Rate limit**: about 6 requests per second (one every 150 ms)
/// - **Hourly quota**: 1000 requests per 3600-second window
/// - **Fallback**: when the user's own key is over its limit, anonymous access
///   takes over for [_keyPause]; when KNMI refuses the key, until a new one.
/// - **Circuit breaker**: when anonymous access is over its limit, pauses for
///   20 seconds.
///
/// Callers call [get] and switch on [KnmiResult]. No status codes, no
/// exception handling, no [block] calls required.
class KnmiApiClient {
  KnmiApiClient({http.Client? httpClient})
      : _client = httpClient ?? http.Client();

  final http.Client _client;

  // --- Rate limit: ~6 req/s to prevent 429 Too Many Requests (KNMI limits strictly) ---
  static const Duration _minInterval = Duration(milliseconds: 150);

  // --- Hourly quota: 1000 req/3600s ---
  static const int _quotaMax = 1000;
  static const Duration _quotaWindow = Duration(seconds: 3600);

  // Throttle queue
  final _queue = Queue<Completer<void>>();
  Timer? _throttleTimer;
  DateTime _lastDispatched = DateTime.fromMillisecondsSinceEpoch(0);

  // Quota tracking
  int _requestsInWindow = 0;
  DateTime _windowStart = clock.now();

  // Circuit breaker
  DateTime? _blockedUntil;

  // Fallback state
  bool _useAnonymousFallback = false;

  /// When the key is worth another try, or `null` if KNMI refused it.
  DateTime? _retryKeyAt;
  static const Duration _keyPause = Duration(minutes: 10);

  bool get isBlocked =>
      _blockedUntil != null && clock.now().isBefore(_blockedUntil!);

  /// True when KNMI's last answer was that the limit is used up.
  bool get isOverQuota => _isOverQuota;
  bool _isOverQuota = false;

  /// Uses the key again after a new one was set.
  void resetFallback() {
    _useAnonymousFallback = false;
    _retryKeyAt = null;
    _blockedUntil = null;
    _requestsInWindow = 0;
  }

  /// Whether KNMI accepts [key] at [uri]. Only a clear refusal counts as no.
  Future<bool> acceptsKey(Uri uri, String key) async {
    try {
      final response = await _client
          .get(uri, headers: {'Authorization': key})
          .timeout(KnmiRadarConstants.requestTimeout);
      return !_isRefused(response);
    } catch (e) {
      debugPrint('KnmiApiClient: could not check the key: $e');
      return true;
    }
  }

  /// Automatically rewrites the URI to the anonymous host if fallback is active.
  Uri _applyFallbackUri(Uri uri) {
    if (_useAnonymousFallback && uri.host == 'api.dataplatform.knmi.nl') {
      return uri.replace(host: 'anonymous.api.dataplatform.knmi.nl');
    }
    return uri;
  }

  /// Automatically strips the Authorization header if fallback is active.
  Map<String, String>? _applyFallbackHeaders(Map<String, String>? headers) {
    if (_useAnonymousFallback && headers != null) {
      final newHeaders = Map<String, String>.from(headers);
      newHeaders.remove('Authorization');
      return newHeaders;
    }
    return headers;
  }

  /// Closes the underlying HTTP client and releases resources.
  void close() {
    _throttleTimer?.cancel();
    _client.close();
  }

  /// Makes a GET request to [uri], fully respecting the rate limit, quota,
  /// and any active circuit breaker.
  Future<KnmiResult> get(Uri uri, {Map<String, String>? headers}) async {
    if (isBlocked) {
      return KnmiQuotaExceeded(_blockedUntil!);
    }

    // Wait for a rate-limit slot
    await _acquireSlot();
    if (_retryKeyAt?.isBefore(clock.now()) ?? false) resetFallback();

    // Double-check after waiting in queue — may have been blocked while waiting
    if (isBlocked) {
      return KnmiQuotaExceeded(_blockedUntil!);
    }

    // Check quota before dispatching
    _refreshQuotaWindow();
    if (_requestsInWindow >= _quotaMax) {
      _triggerCircuitBreaker(reason: 'local quota counter reached', uri: uri);
      if (isBlocked) return KnmiQuotaExceeded(_blockedUntil!);
    }

    _requestsInWindow++;

    final targetUri = _applyFallbackUri(uri);
    final targetHeaders = _applyFallbackHeaders(headers);

    final http.Response response;
    try {
      response = await _client
          .get(targetUri, headers: targetHeaders)
          .timeout(KnmiRadarConstants.requestTimeout);
    } on TimeoutException {
      return KnmiError(408, 'Request timed out');
    } catch (e) {
      return KnmiError(500, e.toString());
    }

    // Detect quota exhaustion from the server, or a key it does not accept.
    final keyRefused = targetHeaders?['Authorization'] != null &&
        _isRefused(response);
    if (keyRefused || _isQuotaExceededResponse(response)) {
      debugPrint('KNMI refused: ${response.statusCode} - ${response.body} for $targetUri');
      _triggerCircuitBreaker(
        reason: keyRefused
            ? 'key not accepted'
            : 'server quota/rate exceeded response (${response.statusCode})',
        uri: targetUri,
        keyRefused: keyRefused,
      );
      if (isBlocked) return KnmiQuotaExceeded(_blockedUntil!);
      
      // If we just switched to fallback, retry the request once on the anonymous endpoint
      final retryUri = _applyFallbackUri(uri);
      final retryHeaders = _applyFallbackHeaders(headers);
      final http.Response retryResponse;
      try {
        retryResponse = await _client
            .get(retryUri, headers: retryHeaders)
            .timeout(KnmiRadarConstants.requestTimeout);
      } on TimeoutException {
        return KnmiError(408, 'Retry request timed out');
      } catch (e) {
        return KnmiError(500, e.toString());
      }
      
      if (retryResponse.statusCode != 200) {
        debugPrint('KNMI Retry non-200 response: ${retryResponse.statusCode} - ${retryResponse.body} for $retryUri');
        _isOverQuota = _isQuotaExceededResponse(retryResponse);
        return KnmiError(retryResponse.statusCode, retryResponse.body);
      }
      _isOverQuota = false;
      return KnmiSuccess(retryResponse);
    }

    if (response.statusCode != 200) {
      debugPrint('KNMI Non-200 response: ${response.statusCode} - ${response.body} for $targetUri');
      return KnmiError(response.statusCode, response.body);
    }

    _isOverQuota = false;
    return KnmiSuccess(response);
  }

  /// Makes a GET request returning raw bytes, e.g. for WMS tile images.
  /// Returns [null] transparently when the circuit breaker is open.
  Future<Uint8List?> getBytes(Uri uri, {Map<String, String>? headers}) async {
    final result = await get(uri, headers: headers);
    return switch (result) {
      KnmiSuccess(:final response) =>
        response.bodyBytes.isNotEmpty ? response.bodyBytes : null,
      KnmiQuotaExceeded() => null,
      KnmiError(:final statusCode) =>
        throw Exception('KNMI tile error $statusCode'),
    };
  }

  // ---------------------------------------------------------------------------
  // Internals
  // ---------------------------------------------------------------------------

  Future<void> _acquireSlot() {
    final completer = Completer<void>();
    _queue.add(completer);
    _processQueue();
    return completer.future;
  }

  void _processQueue() {
    if (_throttleTimer != null || _queue.isEmpty) return;

    final now = clock.now();
    final elapsed = now.difference(_lastDispatched);

    if (elapsed >= _minInterval) {
      _releaseNext();
    } else {
      _throttleTimer = Timer(_minInterval - elapsed, () {
        _throttleTimer = null;
        _processQueue();
      });
    }
  }

  void _releaseNext() {
    if (_queue.isEmpty) return;
    _lastDispatched = clock.now();
    _queue.removeFirst().complete();
    if (_queue.isNotEmpty) {
      _processQueue();
    }
  }

  void _refreshQuotaWindow() {
    final now = clock.now();
    if (now.difference(_windowStart) >= _quotaWindow) {
      _requestsInWindow = 0;
      _windowStart = now;
    }
  }

  bool _isRefused(http.Response response) =>
      (response.statusCode == 401 || response.statusCode == 403) &&
      !_isQuotaExceededResponse(response);

  bool _isQuotaExceededResponse(http.Response response) => switch (response) {
        http.Response(statusCode: 429) => true,
        http.Response(statusCode: 403, :final body)
            when body.toLowerCase().contains('quota') ||
                body.toLowerCase().contains('rate limit') ||
                body.toLowerCase().contains('exceeded') =>
          true,
        _ => false,
      };

  void _triggerCircuitBreaker({
    required String reason,
    Uri? uri,
    bool keyRefused = false,
  }) {
    final isAlreadyAnonymous = _useAnonymousFallback ||
        (uri != null && uri.host.startsWith('anonymous.'));

    if (isAlreadyAnonymous) {
      _isOverQuota = true;
      if (isBlocked) return; // Already open — stay silent

      // Rate-limited or throttled on anonymous endpoint: back off briefly (20 seconds).
      // Never block until the next hour, which would lock the user out for up to 60 minutes.
      final resumeTime = clock.now().add(const Duration(seconds: 20));
      _blockedUntil = resumeTime;

      debugPrint(
        'KnmiApiClient: Temporary rate limit backoff in anonymous mode ($reason). '
        'Requests paused until $resumeTime.',
      );
    } else {
      _useAnonymousFallback = true;
      _retryKeyAt = keyRefused ? null : clock.now().add(_keyPause);
      _requestsInWindow = 0; // Reset local quota tracking for fallback

      debugPrint(
        'KnmiApiClient: Primary API limits exceeded ($reason). '
        'Switching to anonymous API fallback.',
      );
    }
  }
}

