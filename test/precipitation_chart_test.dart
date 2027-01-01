import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_weather/controllers/radar_controller.dart';
import 'package:flutter_weather/domain/models/radar_frame.dart';
import 'package:flutter_weather/domain/models/weather_models.dart';
import 'package:flutter_weather/l10n/l10n.dart';
import 'package:flutter_weather/utils/radar_palette.dart';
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

  testWidgets('fills the rain with the colours of the map, up to its peak', (
    tester,
  ) async {
    final controller = RadarController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _app(
        PrecipitationChart(
          forecast: _forecast([0.0, 5.0, 0.0]),
          controller: controller,
          localNow: DateTime.utc(2026, 12, 21, 19),
        ),
      ),
    );

    final chart = tester.widget<LineChart>(find.byType(LineChart));
    expect(
      chart.duration,
      Duration.zero,
      reason: 'an animation moves the colours away from their amount',
    );
    final fill =
        chart.data.lineBarsData.single.belowBarData.gradient! as LinearGradient;
    final plain = [for (final (_, color) in RadarPalette.light.legend) color];
    expect(fill.colors.first, plain.first);
    expect(fill.colors, containsAllInOrder(plain.take(3)));
    // Not the colours of 10 and 30 mm/h: it does not rain that hard.
    expect(fill.colors, isNot(contains(plain[4])));
    expect(fill.colors, isNot(contains(plain[5])));
    // No hard edges: two colours never meet at one height.
    for (final (i, stop) in fill.stops!.indexed.skip(1)) {
      expect(stop, greaterThan(fill.stops![i - 1]));
    }
  });

  testWidgets('advances chart window with time and drops past rain', (
    tester,
  ) async {
    final controller = RadarController();
    addTearDown(controller.dispose);
    final start = DateTime.utc(2026, 12, 21, 19);
    // Rain at 19:00 and 19:05, dry from 19:10 through 20:55.
    final forecast = _forecast([4.0, 2.0, ...List.filled(22, 0.0)]);

    Future<LineChartData> pumpAt(DateTime nowUtc) async {
      await tester.pumpWidget(
        _app(
          PrecipitationChart(
            forecast: forecast,
            controller: controller,
            localNow: nowUtc,
          ),
        ),
      );
      return tester.widget<LineChart>(find.byType(LineChart)).data;
    }

    // 2 minutes into the forecast: minX is nowUtc, first spot interpolated.
    final t1 = start.add(const Duration(minutes: 2));
    final data1 = await pumpAt(t1);
    expect(data1.minX, t1.millisecondsSinceEpoch.toDouble());
    expect(data1.maxX, forecast.times.last.millisecondsSinceEpoch.toDouble());
    final spots1 = data1.lineBarsData.single.spots;
    expect(spots1.first.x, t1.millisecondsSinceEpoch.toDouble());
    expect(spots1[1].x, forecast.times[1].millisecondsSinceEpoch.toDouble());
    expect(find.text('No rain expected'), findsNothing);

    // Near the end of the last wet step (19:05..19:10): current step intensity
    // still counts toward peak so the chart doesn't shrink mid-shower.
    final t1b = start.add(const Duration(minutes: 9, seconds: 50));
    final data1b = await pumpAt(t1b);
    expect(data1b.minX, t1b.millisecondsSinceEpoch.toDouble());
    expect(find.text('No rain expected'), findsNothing);
    expect(
      tester.getSize(find.byType(LineChart)).height,
      greaterThan(100),
    );

    // 15 minutes later: past rain is dropped and dry state shows.
    final t2 = start.add(const Duration(minutes: 15));
    final data2 = await pumpAt(t2);
    expect(data2.minX, t2.millisecondsSinceEpoch.toDouble());
    expect(
      data2.lineBarsData.single.spots.every((s) => s.x >= data2.minX),
      isTrue,
    );
    expect(find.text('No rain expected'), findsOneWidget);

    // After the forecast ends: future empty window, never falsely dry.
    final t3 = start.add(const Duration(hours: 3));
    final data3 = await pumpAt(t3);
    expect(data3.minX, t3.millisecondsSinceEpoch.toDouble());
    expect(
      data3.maxX,
      t3.add(const Duration(hours: 2)).millisecondsSinceEpoch.toDouble(),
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
