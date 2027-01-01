import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_weather/l10n/l10n.dart';
import 'package:flutter_weather/theme.dart';
import 'package:flutter_weather/utils/sun_path.dart';
import 'package:flutter_weather/widgets/day_sun_tile.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('both times fit on a small phone, in every language', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(256, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    for (final locale in AppLocalizations.supportedLocales) {
      for (final scale in [1.0, 1.3, 2.0]) {
        for (final use24Hour in [true, false]) {
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.darkTheme,
              locale: locale,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: MediaQuery(
                data: MediaQueryData(
                  textScaler: TextScaler.linear(scale),
                  alwaysUse24HourFormat: use24Hour,
                ),
                child: SingleChildScrollView(
                  child: DaySunTile(
                    path: SunPath(
                      sunrise: DateTime.utc(2026, 6, 21, 3, 18),
                      sunset: DateTime.utc(2026, 6, 21, 20, 3),
                    ),
                    utcOffset: const Duration(hours: 2),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(
            tester.takeException(),
            isNull,
            reason: '$locale, text $scale, 24 hours: $use24Hour',
          );
        }
      }
    }
  });
}
