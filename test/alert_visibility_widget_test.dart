import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_weather/domain/models/weather_models.dart';
import 'package:flutter_weather/l10n/l10n.dart';
import 'package:flutter_weather/widgets/severe_alert_card.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('Alert Visibility & Anti-Hardcoding Automated Invariant Tests', () {
    testWidgets('SevereAlertCard shows the alert in the app language', (
      WidgetTester tester,
    ) async {
      Future<void> pump(Locale locale) => tester.pumpWidget(
            MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: locale,
              home: const Scaffold(
                body: SevereAlertCard(
                  alert: WeatherAlert(kind: WeatherAlertKind.heavyRain),
                ),
              ),
            ),
          );

      await pump(const Locale('en'));
      expect(find.text('Heavy Rain Warning'), findsOneWidget);
      expect(
        find.text('Extreme precipitation expected in the next 2 hours.'),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);

      await pump(const Locale('nl'));
      await tester.pumpAndSettle();
      expect(find.text('Waarschuwing voor zware regen'), findsOneWidget);
    });
  });
}
