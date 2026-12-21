import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_weather/l10n/l10n.dart';
import 'package:flutter_weather/models/weather_models.dart';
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

    test('Architecture: No hardcoded static alert titles exist in widget trees', () {
      final widgetsDir = Directory('lib/widgets');
      final screensDir = Directory('lib/screens');

      final files = [
        ...widgetsDir.listSync(recursive: true),
        ...screensDir.listSync(recursive: true),
      ].whereType<File>().where((f) => f.path.endsWith('.dart'));

      final violations = <String>[];
      for (final file in files) {
        final content = file.readAsStringSync();
        // Disallow static text mocking alert titles in UI
        if (content.contains("'Severe Weather Alert'") ||
            content.contains('"Severe Weather Alert"')) {
          violations.add('${file.path}: Contains hardcoded "Severe Weather Alert" string');
        }
      }

      expect(
        violations,
        isEmpty,
        reason: 'Alert titles must come from WeatherAlert model or WeatherAlertAnalyzer, never hardcoded.',
      );
    });
  });
}
