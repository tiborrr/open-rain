import 'dart:ui' show Locale, PlatformDispatcher;

import 'package:flutter/widgets.dart';

import 'app_localizations.dart';

export 'app_localizations.dart';

/// Texts in the user's language. Add a text to `app_en.arb` and translate it
/// in every other `app_<lang>.arb`; `test/l10n_test.dart` checks both.
extension AppLocalizationsContext on BuildContext {
  AppLocalizations get l10n => AppLocalizations.of(this);
}

/// Texts in the device language, for code without a [BuildContext], such as
/// notifications from the background isolate. Falls back to English.
AppLocalizations deviceLocalizations() =>
    localizationsFor(PlatformDispatcher.instance.locales);

/// Texts for the first of [preferred] that the app supports, else English.
AppLocalizations localizationsFor(List<Locale> preferred) =>
    lookupAppLocalizations(
      basicLocaleListResolution(preferred, AppLocalizations.supportedLocales),
    );
