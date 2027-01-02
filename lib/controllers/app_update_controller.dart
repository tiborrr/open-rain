import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

/// Whether Google Play has a newer version for this device. The other
/// platforms have no store version, so there it never has.
class AppUpdateController extends ChangeNotifier {
  /// Answered by `MainActivity.kt`.
  @visibleForTesting
  static const channel = MethodChannel('com.casteleijn.openrain/app_update');

  static const _dismissedKey = 'app_update_dismissed';
  static const _checkInterval = Duration(hours: 1);
  static final _storePage = Uri.parse(
    'https://play.google.com/store/apps/details?id=com.casteleijn.openrain',
  );

  /// The version code to offer, or `null` when there is none or the user does
  /// not want that one.
  int? get offered => _offered;
  int? _offered;

  DateTime? _checkedAt;
  bool _disposed = false;

  /// Asks Google Play, at most once an hour. Call it at each start and return.
  Future<void> check() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    final now = clock.now();
    final last = _checkedAt;
    if (last != null && now.difference(last) < _checkInterval) return;
    _checkedAt = now;
    try {
      final available = await channel.invokeMethod<int>('availableVersionCode');
      final dismissed = await SharedPreferencesAsync().getInt(_dismissedKey);
      _offer(available == dismissed ? null : available);
    } catch (e) {
      // No Google Play, or the app did not come from it.
      debugPrint('App update: $e');
    }
  }

  Future<void> openStore() async {
    try {
      await launchUrl(_storePage, mode: LaunchMode.externalApplication);
    } catch (e) {
      debugPrint('App update: $e');
    }
  }

  /// Hides the offer until there is a still newer version.
  Future<void> dismiss() async {
    final version = _offered;
    if (version == null) return;
    _offer(null);
    await SharedPreferencesAsync().setInt(_dismissedKey, version);
  }

  void _offer(int? version) {
    if (_disposed || version == _offered) return;
    _offered = version;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
