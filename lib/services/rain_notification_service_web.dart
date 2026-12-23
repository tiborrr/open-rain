// Web only: `rain_notification_service.dart` picks it with a conditional import.
import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter/foundation.dart';
import 'package:web/web.dart' as web;

import '../l10n/l10n.dart';
import 'rain_alerts_platform.dart';
import 'rain_check_runner.dart';
import 'rain_forecast_analyzer.dart';

/// Web implementation of the rain notification service.
///
/// The browser has no reliable true-background scheduler for a Flutter web
/// app: Service Worker periodic sync is limited to installed PWAs on a few
/// browsers. Instead we run the same [RainCheckRunner] in the foreground on
/// a 15-minute [Timer] whenever the tab is open, and fire a browser
/// `Notification` if the analyzer finds imminent rain. This matches the
/// mobile cadence and shares 100% of the detection logic.
class PlatformRainNotificationService implements RainAlertsPlatform {
  PlatformRainNotificationService();

  static const Duration _checkInterval = Duration(minutes: 15);
  static const Duration _initialDelay = Duration(seconds: 5);

  Timer? _timer;

  @override
  bool get isSupported => globalContext.has('Notification');

  @override
  Future<bool> hasPermission() async =>
      isSupported && web.Notification.permission == 'granted';

  @override
  Future<bool> requestPermission() async =>
      await hasPermission() ||
      (await web.Notification.requestPermission().toDart).toDart == 'granted';

  @override
  Future<void> start() async {
    _timer?.cancel();
    _timer = Timer.periodic(_checkInterval, (_) => _check());
    unawaited(Future.delayed(_initialDelay, _check));
  }

  @override
  Future<void> stop() async {
    _timer?.cancel();
    _timer = null;
  }

  Future<void> _check() async {
    if (_timer == null) return;
    try {
      final forecast = await RainCheckRunner.check();
      if (forecast == null) return;
      _show(forecast);
      await RainCheckRunner.markNotified(forecast);
    } catch (e, st) {
      debugPrint('Web rain check failed: $e\n$st');
    }
  }

  void _show(RainForecast forecast) {
    final l10n = deviceLocalizations();
    web.Notification(
      rainNotificationTitle(
        l10n,
        forecast,
        alwaysUse24Hour:
            PlatformDispatcher.instance.alwaysUse24HourFormat,
      ),
      web.NotificationOptions(
        body: rainNotificationBody(l10n, forecast),
        tag: 'rain_alerts',
      ),
    );
  }
}
