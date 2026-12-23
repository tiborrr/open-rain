import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_weather/controllers/radar_controller.dart';
import 'package:flutter_weather/domain/models/radar_frame.dart';
import 'package:flutter_weather/domain/models/weather_models.dart';
import 'package:flutter_weather/l10n/l10n.dart';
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

  testWidgets('shows loading state while waiting for radar frames and enables play once loaded', (
    tester,
  ) async {
    final controller = RadarController();
    addTearDown(controller.dispose);
    final now = DateTime.utc(2026, 12, 21, 19, 30);

    await tester.pumpWidget(
      _app(
        PrecipitationChart(
          forecast: _forecast([0.0, 0.5, 1.0]),
          controller: controller,
          localNow: now,
          isRadarLoading: true,
        ),
      ),
    );

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Updating with live radar…'), findsOneWidget);
    expect(find.byIcon(Icons.play_arrow), findsNothing);
    expect(find.text('Drag to move the radar'), findsNothing);

    // Once radar frames arrive, playback controls and drag hint appear.
    controller.updateFrames([
      RadarFrame(frameId: 'f1', time: now),
      RadarFrame(frameId: 'f2', time: now.add(const Duration(minutes: 5))),
    ]);
    await tester.pumpWidget(
      _app(
        PrecipitationChart(
          forecast: _forecast([0.0, 0.5, 1.0]),
          controller: controller,
          localNow: now,
        ),
      ),
    );

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.byIcon(Icons.play_arrow), findsOneWidget);
    expect(find.text('Drag to move the radar'), findsOneWidget);

    // When radar finished without frames, play button is disabled and drag hint is hidden.
    controller.updateFrames(const []);
    await tester.pump();
    final playButton = tester.widget<IconButton>(find.byType(IconButton));
    expect(playButton.onPressed, isNull);
    expect(find.text('Drag to move the radar'), findsNothing);
  });

  testWidgets('offers no radar controls when the radar has no images', (
    tester,
  ) async {
    final controller = RadarController();
    addTearDown(controller.dispose);
    final now = DateTime.utc(2026, 12, 21, 19, 5);
    controller
      ..updateFrames([RadarFrame(frameId: 'a', time: now)])
      ..play();

    await tester.pumpWidget(
      _app(
        PrecipitationChart(
          forecast: _forecast([0.0, 0.5, 1.0]),
          controller: controller,
          localNow: now,
        ),
      ),
    );
    expect(find.byIcon(Icons.pause), findsOneWidget);
    expect(find.text('Drag to move the radar'), findsOneWidget);

    controller.hasImages = false;
    await tester.pump();
    expect(find.byIcon(Icons.pause), findsNothing);
    expect(find.text('Drag to move the radar'), findsNothing);
    expect(find.text('Drag to see the amounts'), findsOneWidget);
    controller.pause();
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
      for (final isRadarLoading in [true, false]) {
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
                    isRadarLoading: isRadarLoading,
                  ),
                ),
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull);
      }
    }
  });
}
