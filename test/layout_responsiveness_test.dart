import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_weather/domain/models/weather_models.dart';
import 'package:flutter_weather/l10n/l10n.dart';
import 'package:flutter_weather/widgets/air_quality_card.dart';
import 'package:flutter_weather/widgets/current_conditions_card.dart';
import 'package:flutter_weather/widgets/forecast_widgets.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  // Every language: translations differ in length.
  for (final locale in AppLocalizations.supportedLocales) {
    group('Layout & Responsiveness Tests ($locale)', () {
      testWidgets('CurrentConditionsCard renders without overflow on narrow width and 2x text scale', (tester) async {
        tester.view.physicalSize = const Size(320, 600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final current = CurrentWeather(
          temperature: -18.5,
          humidity: 95,
          precipitation: 12.4,
          weatherCode: 65,
          windGust: 45.0,
          lat: 52.0,
          lon: 5.0,
        );

        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: locale,
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 600),
                textScaler: TextScaler.linear(2.0),
              ),
              child: Scaffold(
                body: SingleChildScrollView(
                  child: CurrentConditionsCard(current: current),
                ),
              ),
            ),
          ),
        );

        expect(tester.takeException(), isNull);
      });

      testWidgets('AirQualityCard renders without overflow on narrow width and 2x text scale', (tester) async {
        tester.view.physicalSize = const Size(320, 600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final airQuality = AirQuality(
          aqi: 99,
          pm2_5: 45.5,
          ozone: 160.0,
        );

        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: locale,
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 600),
                textScaler: TextScaler.linear(2.0),
              ),
              child: Scaffold(
                body: SingleChildScrollView(
                  child: AirQualityCard(airQuality: airQuality),
                ),
              ),
            ),
          ),
        );

        expect(tester.takeException(), isNull);
      });

      testWidgets('HourlyForecastList and DailyForecastList render without overflow on narrow width and large text scale', (tester) async {
        tester.view.physicalSize = const Size(320, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final now = DateTime.utc(2026, 9, 11, 12);
        final hourly = HourlyForecast(
          times: List.generate(24, (i) => now.add(Duration(hours: i))),
          temperatures: List.generate(24, (i) => 15.0 + i),
          weatherCodes: List.generate(24, (i) => 1),
        );

        final daily = DailyForecast(
          times: List.generate(14, (i) => now.add(Duration(days: i))),
          maxTemps: List.generate(14, (i) => 22.0),
          minTemps: List.generate(14, (i) => 12.0),
          weatherCodes: List.generate(14, (i) => 1),
        );

        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: locale,
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 800),
                textScaler: TextScaler.linear(1.8),
              ),
              child: Scaffold(
                body: SingleChildScrollView(
                  child: Column(
                    children: [
                      HourlyForecastList(
                        forecast: hourly,
                        utcOffset: Duration.zero,
                        localNow: now,
                      ),
                      DailyForecastList(
                        forecast: daily,
                        utcOffset: Duration.zero,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );

        expect(tester.takeException(), isNull);
      });
    });
  }
}
