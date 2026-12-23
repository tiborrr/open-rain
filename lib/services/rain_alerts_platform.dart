/// What rain alerts need from the platform: permission, a schedule for the
/// check, and a way to show the notification.
abstract interface class RainAlertsPlatform {
  /// False where the app cannot send notifications, such as on macOS.
  bool get isSupported;

  /// Whether notifications are allowed now. Never asks the user.
  Future<bool> hasPermission();

  /// Asks the user, if the system still allows asking. Returns the outcome.
  Future<bool> requestPermission();

  /// Starts the regular rain check.
  Future<void> start();

  /// Stops the regular rain check.
  Future<void> stop();
}
