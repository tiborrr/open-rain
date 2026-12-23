import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';

import '../l10n/l10n.dart';

/// Writes clock times the way the device is set: `15:20` or `3:20 PM`.
class ClockFormat {
  const ClockFormat({required this.localeName, required this.use24Hour});

  factory ClockFormat.of(BuildContext context) {
    return ClockFormat.forDevice(
      context.l10n.localeName,
      alwaysUse24Hour: MediaQuery.alwaysUse24HourFormatOf(context),
    );
  }

  /// [alwaysUse24Hour] is the device's own setting.
  factory ClockFormat.forDevice(
    String localeName, {
    required bool alwaysUse24Hour,
  }) => ClockFormat(
    localeName: localeName,
    use24Hour:
        alwaysUse24Hour ||
        // Dutch, German and French have no AM and PM.
        !(DateFormat.jm(localeName).pattern ?? '').contains('a'),
  );

  final String localeName;
  final bool use24Hour;

  /// The hours and minutes of [local].
  String time(DateTime local) =>
      (use24Hour ? DateFormat.Hm(localeName) : DateFormat.jm(localeName))
          .format(local);

  /// A whole hour, short enough for a narrow column.
  String hour(DateTime local) =>
      use24Hour ? time(local) : DateFormat.j(localeName).format(local);

  /// [utc] as a clock time at the place. On another day than today the
  /// weekday comes first.
  String at(
    DateTime utc, {
    required Duration utcOffset,
    required DateTime nowUtc,
  }) {
    final local = utc.toUtc().add(utcOffset);
    final now = nowUtc.toUtc().add(utcOffset);
    final isToday =
        local.year == now.year &&
        local.month == now.month &&
        local.day == now.day;
    return isToday
        ? time(local)
        : '${DateFormat.E(localeName).format(local)} ${time(local)}';
  }
}
