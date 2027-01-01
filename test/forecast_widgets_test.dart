import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_weather/domain/models/weather_models.dart';
import 'package:flutter_weather/l10n/l10n.dart';
import 'package:flutter_weather/utils/clock_format.dart';
import 'package:flutter_weather/widgets/forecast_widgets.dart';
import 'package:flutter_weather/widgets/weather_glyph.dart';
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

    // 07:00 is the current hour; 08:00 comes next.
    // The test device uses AM and PM.
    expect(find.text('6\u202fAM'), findsNothing);
    expect(find.text('7\u202fAM'), findsOneWidget);
    expect(find.text('8\u202fAM'), findsOneWidget);
    expect(find.text('80%'), findsOneWidget);
    expect(find.text('3%'), findsNothing, reason: 'too small to matter');
  });

  testWidgets('the icons of the hours move, but not as one', (tester) async {
    final now = DateTime.utc(2026, 12, 21, 7);
    await tester.pumpWidget(
      _app(
        HourlyForecastList(
          forecast: HourlyForecast(
            times: List.generate(24, (i) => now.add(Duration(hours: i))),
            temperatures: List.filled(24, 6.0),
            weatherCodes: List.filled(24, 63),
          ),
          utcOffset: Duration.zero,
          localNow: now,
        ),
      ),
    );
    await tester.pump();
    final glyphs = tester
        .widgetList<WeatherGlyph>(find.byType(WeatherGlyph))
        .toList();
    final before = glyphs.first.seconds!.value;
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(glyphs.first.seconds!.value, greaterThan(before));
    expect({for (final glyph in glyphs) glyph.ahead}, hasLength(24));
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

  testWidgets('min and max stand once, above the temperatures of each day', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        DailyForecastList(
          forecast: DailyForecast(
            times: [DateTime.utc(2026, 12, 21), DateTime.utc(2026, 12, 22)],
            maxTemps: const [4, -2],
            minTemps: const [1, -12],
            weatherCodes: const [3, 3],
          ),
          utcOffset: Duration.zero,
          nowUtc: DateTime.utc(2026, 12, 21, 9),
        ),
      ),
    );
    double right(String text) => tester.getTopRight(find.text(text)).dx;
    for (final (label, values) in [
      ('min', ['1°', '-12°']),
      ('max', ['4°', '-2°']),
    ]) {
      for (final value in values) {
        expect(right(value), right(label), reason: '$value under $label');
      }
    }
  });

  testWidgets('a tap opens the details of a day, and closes them', (
    tester,
  ) async {
    // As Open-Meteo answers, here for a place in UTC+1. The sun does not rise on
    // the second day, and does not set on the third.
    final forecast = DailyForecast.fromJson({
      'time': ['2026-12-21', '2026-12-22', '2026-12-23'],
      'temperature_2m_max': [6, 6, 6],
      'temperature_2m_min': [2, 2, 2],
      'weather_code': [3, 3, 3],
      'sunrise': ['2026-12-21T08:45', '2026-12-22T00:00', '2026-12-23T00:00'],
      'sunset': ['2026-12-21T16:31', '2026-12-22T00:00', '2026-12-24T00:00'],
      'uv_index_max': [2.6, null, 0],
      'relative_humidity_2m_mean': [91, null, 80],
      'wind_speed_10m_max': [21.4, null, 10],
      'wind_gusts_10m_max': [40, null, 20],
      'wind_direction_10m_dominant': [222, null, 350],
    }, 3600);
    await tester.pumpWidget(
      _app(
        DailyForecastList(
          forecast: forecast,
          utcOffset: const Duration(hours: 1),
          nowUtc: DateTime.utc(2026, 12, 21, 9),
        ),
      ),
    );
    expect(find.text('Sunrise'), findsNothing);

    await tester.tap(find.text('Today'));
    await tester.pump();
    expect(find.text('8:45\u202fAM', findRichText: true), findsOneWidget);
    expect(find.text('4:31\u202fPM', findRichText: true), findsOneWidget);
    expect(find.text('3 moderate', findRichText: true), findsOneWidget);
    expect(find.textContaining('7 h 46 min'), findsOneWidget);
    expect(
      find.bySemanticsLabel(
        'Sunrise 8:45\u202fAM\nSunset 4:31\u202fPM\n7 h 46 min of daylight',
      ),
      findsOneWidget,
    );
    expect(find.text('91%'), findsOneWidget);
    expect(find.text('Wind · SW'), findsOneWidget);
    expect(find.text('21 km/h', findRichText: true), findsOneWidget);
    expect(find.text('Gusts 40 km/h'), findsOneWidget);

    await tester.ensureVisible(find.text('Tomorrow'));
    await tester.tap(find.text('Tomorrow'));
    await tester.pump();
    expect(find.text('Sunrise'), findsNothing);
    expect(find.text('Humidity'), findsNothing);
    expect(forecast.detailsAt(2).sunset, isNull);
    expect(forecast.detailsAt(2).windDirection, WindDirection.n);

    await tester.ensureVisible(find.text('Today'));
    await tester.tap(find.text('Today'));
    await tester.pump();
    await tester.tap(find.text('Today'));
    await tester.pump();
    expect(find.text('Sunrise'), findsNothing);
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

  testWidgets('a day with rain and snow names both', (tester) async {
    await tester.pumpWidget(
      _app(
        DailyForecastList(
          forecast: _days(2).copyWith(rainAndSnow: [(63, 71), null]),
          utcOffset: Duration.zero,
          nowUtc: DateTime.utc(2026, 12, 21, 9),
        ),
      ),
    );
    final glyphs = tester
        .widgetList<WeatherGlyph>(find.byType(WeatherGlyph))
        .map((glyph) => glyph.semanticLabel);
    expect(glyphs, ['Moderate rain · Light snow', 'Overcast']);

    await tester.tap(find.text('Today'));
    await tester.pump();
    expect(find.textContaining('Moderate rain · Light snow'), findsOne);
  });
}
