import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_weather/domain/models/weather_models.dart';
import 'package:flutter_weather/l10n/l10n.dart';
import 'package:flutter_weather/utils/clock_format.dart';
import 'package:flutter_weather/widgets/forecast_widgets.dart';
import 'package:material_ui/material_ui.dart';

Widget _app(Widget child) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: Scaffold(body: SingleChildScrollView(child: child)),
);

DailyForecast _days(int count) {
  final start = DateTime.utc(2026, 12, 21);
  return DailyForecast(
    times: List.generate(count, (i) => start.add(Duration(days: i))),
    maxTemps: List.filled(count, 10.0),
    minTemps: List.filled(count, 5.0),
    weatherCodes: List.filled(count, 3),
  );
}

void main() {
  testWidgets('the hourly strip starts at the current hour of the location', (
    tester,
  ) async {
    // 07:45 in a UTC+1 location. Open-Meteo hours are UTC: 05:00Z is 06:00
    // there, which is already past.
    final firstHour = DateTime.utc(2026, 12, 21, 5);
    final hourly = HourlyForecast(
      times: List.generate(20, (i) => firstHour.add(Duration(hours: i))),
      temperatures: List.filled(20, 6.0),
      weatherCodes: List.filled(20, 3),
      // For the hours from 05:00Z on: 80% belongs to 08:00 local (07:00Z).
      rainChances: [0, 0, 80, 3],
    );

    await tester.pumpWidget(
      _app(
        HourlyForecastList(
          forecast: hourly,
          utcOffset: const Duration(hours: 1),
          localNow: DateTime.utc(2026, 12, 21, 7, 45),
        ),
      ),
    );

    // 07:00 is the current hour, shown as "Now"; 08:00 comes next.
    expect(find.text('Now'), findsOneWidget);
    // The test device uses AM and PM.
    expect(find.text('6\u202fAM'), findsNothing);
    expect(find.text('7\u202fAM'), findsNothing);
    expect(find.text('8\u202fAM'), findsOneWidget);
    expect(find.text('80%'), findsOneWidget);
    expect(find.text('3%'), findsNothing, reason: 'too small to matter');
  });

  testWidgets('the outlook offers the days it does not show yet', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(DailyForecastList(
          forecast: _days(14),
          utcOffset: Duration.zero,
          nowUtc: DateTime.utc(2026, 12, 21, 9),
        ),
      ),
    );
    expect(find.text('14-DAY OUTLOOK'), findsOneWidget);
    expect(find.text('Show remaining 9 days'), findsOneWidget);

    await tester.tap(find.text('Show remaining 9 days'));
    await tester.pump();
    expect(find.text('Show less'), findsOneWidget);
  });

  testWidgets('a short outlook shows every day and no button', (tester) async {
    await tester.pumpWidget(
      _app(DailyForecastList(
          forecast: _days(3),
          utcOffset: Duration.zero,
          nowUtc: DateTime.utc(2026, 12, 21, 9),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.byType(TextButton), findsNothing);
  });

  testWidgets('days that are over are gone, and rain is shown', (tester) async {
    await tester.pumpWidget(
      _app(
        DailyForecastList(
          forecast: DailyForecast(
            times: [for (var d = 21; d < 24; d++) DateTime.utc(2026, 12, d)],
            maxTemps: const [1, 2, 3],
            minTemps: const [0, 0, 0],
            weatherCodes: const [3, 63, 3],
            precipitationSums: const [9.9, 4.2, 0],
            rainChances: const [99, 85, 0],
          ),
          utcOffset: Duration.zero,
          nowUtc: DateTime.utc(2026, 12, 22, 9),
        ),
      ),
    );
    expect(find.text('Today'), findsOneWidget);
    expect(find.text('4.2 mm'), findsOneWidget);
    expect(find.text('85%'), findsOneWidget);
    expect(find.text('9.9 mm'), findsNothing);
  });

  testWidgets('clock times follow the device and the language', (
    tester,
  ) async {
    Future<String> timeFor(String locale, {required bool use24Hour}) async {
      late String time;
      await tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData(alwaysUse24HourFormat: use24Hour),
          child: Localizations(
            locale: Locale(locale),
            delegates: AppLocalizations.localizationsDelegates,
            child: Builder(
              builder: (context) {
                time = ClockFormat.of(context)
                    .time(DateTime.utc(2026, 12, 21, 15, 5));
                return const SizedBox();
              },
            ),
          ),
        ),
      );
      return time;
    }

    expect(await timeFor('en', use24Hour: true), '15:05');
    expect(await timeFor('en', use24Hour: false), '3:05\u202fPM');
    expect(await timeFor('nl', use24Hour: false), '15:05');
  });
}
