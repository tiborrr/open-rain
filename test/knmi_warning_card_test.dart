import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_weather/domain/models/knmi_warning.dart';
import 'package:flutter_weather/l10n/l10n.dart';
import 'package:flutter_weather/widgets/knmi_warning_card.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  KnmiWarning sampleWarning({
    KnmiWarningLevel level = KnmiWarningLevel.orange,
    DateTime? onset,
    DateTime? expires,
    bool hasExplicitEnd = true,
  }) => KnmiWarning(
    id: 'test-1',
    level: level,
    phenomenon: KnmiWarningPhenomenon.wind,
    onset: onset ?? DateTime.utc(2026, 12, 24, 11),
    expires: expires ?? DateTime.utc(2026, 12, 24, 18),
    hasExplicitEnd: hasExplicitEnd,
    texts: const {
      'en': KnmiWarningText(
        event: 'Severe Wind',
        headline: 'Severe wind gusts up to 100 km/h',
        description: 'Strong gusts may cause travel disruption.',
        instruction: 'Secure loose outdoor items.',
        areaName: 'Utrecht',
      ),
      'nl': KnmiWarningText(
        event: 'Zware windstoten',
        headline: 'Zware windstoten tot 100 km/u',
        description: 'Zware windstoten kunnen hinder veroorzaken.',
        instruction: 'Zet losse spullen vast.',
        areaName: 'Utrecht',
      ),
    },
    webUrl: 'https://www.knmi.nl/nederland-nu/weer/waarschuwingen',
  );

  Future<void> pumpCard(
    WidgetTester tester, {
    required KnmiWarning warning,
    Locale locale = const Locale('en'),
  }) => tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: locale,
      home: Scaffold(
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: KnmiWarningCard(
            warning: warning,
            utcOffset: const Duration(hours: 1),
          ),
        ),
      ),
    ),
  );

  testWidgets('expands on tap to reveal KNMI description, advice and link', (
    tester,
  ) async {
    await withClock(Clock.fixed(DateTime.utc(2026, 12, 24, 12)), () async {
      await pumpCard(tester, warning: sampleWarning());

      expect(find.text('Code orange'), findsOneWidget);
      expect(find.text('KNMI · Utrecht'), findsOneWidget);
      expect(find.text('Severe wind gusts up to 100 km/h'), findsOneWidget);
      expect(
        find.text('Strong gusts may cause travel disruption.'),
        findsNothing,
      );

      await tester.tap(find.byType(KnmiWarningCard));
      await tester.pumpAndSettle();

      expect(
        find.text('Strong gusts may cause travel disruption.'),
        findsOneWidget,
      );
      expect(find.text('Secure loose outdoor items.'), findsOneWidget);
      expect(find.text('More on KNMI.nl'), findsOneWidget);

      await tester.tap(find.byType(KnmiWarningCard));
      await tester.pumpAndSettle();
      expect(
        find.text('Strong gusts may cause travel disruption.'),
        findsNothing,
      );
    });
  });

  testWidgets('uses Dutch text and badge in Dutch locale', (tester) async {
    await withClock(Clock.fixed(DateTime.utc(2026, 12, 24, 12)), () async {
      await pumpCard(
        tester,
        warning: sampleWarning(level: KnmiWarningLevel.red),
        locale: const Locale('nl'),
      );

      expect(find.text('Code rood'), findsOneWidget);
      expect(find.text('Zware windstoten tot 100 km/u'), findsOneWidget);
      expect(find.text('Tot 19:00'), findsOneWidget);
    });
  });

  testWidgets('shows start-to-end window for upcoming warnings', (tester) async {
    await withClock(Clock.fixed(DateTime.utc(2026, 12, 24, 10)), () async {
      await pumpCard(
        tester,
        warning: sampleWarning(
          level: KnmiWarningLevel.yellow,
          onset: DateTime.utc(2026, 12, 24, 13),
          expires: DateTime.utc(2026, 12, 24, 18),
        ),
        locale: const Locale('nl'),
      );

      expect(find.text('Code geel'), findsOneWidget);
      expect(find.text('14:00 tot 19:00'), findsOneWidget);
    });
  });

  testWidgets('omits end time for open-ended active warnings', (tester) async {
    await withClock(Clock.fixed(DateTime.utc(2026, 12, 24, 12)), () async {
      await pumpCard(
        tester,
        warning: sampleWarning(hasExplicitEnd: false),
      );
      expect(find.textContaining('Until'), findsNothing);
    });
  });

  testWidgets('shows Amber warning badge and Met Office source for UK warnings', (
    tester,
  ) async {
    final ukWarning = KnmiWarning(
      id: 'uk-1',
      level: KnmiWarningLevel.orange,
      phenomenon: KnmiWarningPhenomenon.rain,
      onset: DateTime.utc(2026, 12, 24, 11),
      expires: DateTime.utc(2026, 12, 24, 18),
      issuer: 'Met Office',
      texts: const {
        'en': KnmiWarningText(
          event: 'Amber rain warning',
          headline: 'Heavy rain across London',
          description: 'Flooding of a few homes and businesses is possible.',
          areaName: 'London & South East England',
        ),
      },
      webUrl: 'https://www.metoffice.gov.uk/weather/warnings-and-advice/uk-warnings',
    );
    await withClock(Clock.fixed(DateTime.utc(2026, 12, 24, 12)), () async {
      await pumpCard(tester, warning: ukWarning);
      expect(find.text('Amber warning'), findsOneWidget);
      expect(find.text('Met Office · London & South East England'), findsOneWidget);

      await tester.tap(find.byType(KnmiWarningCard));
      await tester.pumpAndSettle();
      expect(find.text('More on Met Office'), findsOneWidget);
    });
  });
}
