import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_weather/controllers/radar_controller.dart';
import 'package:flutter_weather/l10n/l10n.dart';
import 'package:flutter_weather/models/weather_models.dart';
import 'package:flutter_weather/widgets/precipitation_chart.dart';
import 'package:material_ui/material_ui.dart';

Widget _app(Widget child, {Locale locale = const Locale('en')}) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  locale: locale,
  home: Scaffold(body: SingleChildScrollView(child: child)),
);

MinutelyForecast _forecast(List<double> precipitation) {
  final start = DateTime.utc(2026, 12, 21, 19);
  return MinutelyForecast(
    times: List.generate(
      precipitation.length,
      (i) => start.add(Duration(minutes: i * 5)),
    ),
    precipitation: precipitation,
  );
}

void main() {
  testWidgets('no-rain message sits outside the chart plot area', (
    tester,
  ) async {
    final controller = RadarController();
    addTearDown(controller.dispose);
    final now = DateTime.utc(2026, 12, 21, 20, 1);

    await tester.pumpWidget(
      _app(
        PrecipitationChart(
          forecast: _forecast(List.filled(24, 0.0)),
          controller: controller,
          localNow: now,
          utcOffset: const Duration(hours: 1),
        ),
        locale: const Locale('nl'),
      ),
    );

    final messageFinder = find.text('Geen regen verwacht');
    final chartFinder = find.byType(LineChart);
    expect(messageFinder, findsOneWidget);
    expect(chartFinder, findsOneWidget);
    expect(
      tester.getRect(messageFinder).bottom,
      lessThanOrEqualTo(tester.getRect(chartFinder).top),
      reason: 'The no-rain message must not overlap the chart or its tooltip.',
    );

    // Hidden when rain is expected or the series is empty.
    await tester.pumpWidget(
      _app(
        PrecipitationChart(
          forecast: _forecast([0.0, 1.5, 0.0]),
          controller: controller,
          localNow: now,
        ),
      ),
    );
    expect(find.text('No rain expected'), findsNothing);
  });

  testWidgets('renders without overflow on narrow width and 2x text scale', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final controller = RadarController();
    addTearDown(controller.dispose);
    final now = DateTime.utc(2026, 12, 21, 19, 30);

    for (final locale in AppLocalizations.supportedLocales) {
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
                child: PrecipitationChart(
                  forecast: _forecast(List.filled(24, 0.0)),
                  controller: controller,
                  localNow: now,
                ),
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
    }
  });
}
