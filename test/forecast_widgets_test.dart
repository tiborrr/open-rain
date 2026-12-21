import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_weather/domain/models/weather_models.dart';
import 'package:flutter_weather/l10n/l10n.dart';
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
      times: List.generate(30, (i) => firstHour.add(Duration(hours: i))),
      temperatures: List.filled(30, 6.0),
      weatherCodes: List.filled(30, 3),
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
    expect(find.text('06:00'), findsNothing);
    expect(find.text('07:00'), findsNothing);
    expect(find.text('08:00'), findsOneWidget);
  });

  testWidgets('the outlook offers the days it does not show yet', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(DailyForecastList(forecast: _days(14), utcOffset: Duration.zero)),
    );
    expect(find.text('14-DAY OUTLOOK'), findsOneWidget);
    expect(find.text('Show remaining 9 days'), findsOneWidget);

    await tester.tap(find.text('Show remaining 9 days'));
    await tester.pump();
    expect(find.text('Show less'), findsOneWidget);
  });

  testWidgets('a short outlook shows every day and no button', (tester) async {
    await tester.pumpWidget(
      _app(DailyForecastList(forecast: _days(3), utcOffset: Duration.zero)),
    );
    expect(tester.takeException(), isNull);
    expect(find.byType(TextButton), findsNothing);
  });
}
