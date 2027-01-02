import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_weather/controllers/app_update_controller.dart';
import 'package:flutter_weather/controllers/rain_alerts_controller.dart';
import 'package:flutter_weather/domain/models/dashboard_layout.dart';
import 'package:flutter_weather/domain/models/weather_models.dart';
import 'package:flutter_weather/l10n/l10n.dart';
import 'package:flutter_weather/providers/location_provider.dart';
import 'package:flutter_weather/providers/radar_provider.dart';
import 'package:flutter_weather/screens/home_screen.dart';
import 'package:flutter_weather/services/precipitation_nowcast_service.dart';
import 'package:flutter_weather/services/rain_widget_platform.dart';
import 'package:flutter_weather/theme.dart';
import 'package:flutter_weather/utils/result.dart';
import 'package:flutter_weather/view_models/home_view_model.dart';
import 'package:flutter_weather/widgets/air_quality_card.dart';
import 'package:flutter_weather/widgets/app_update_notice.dart';
import 'package:flutter_weather/widgets/attribution_footer.dart';
import 'package:flutter_weather/widgets/basemap_layer.dart';
import 'package:flutter_weather/widgets/current_conditions_card.dart';
import 'package:flutter_weather/widgets/forecast_widgets.dart';
import 'package:flutter_weather/widgets/location_search_overlay.dart';
import 'package:flutter_weather/widgets/precipitation_chart.dart';
import 'package:flutter_weather/widgets/radar_controls.dart';
import 'package:flutter_weather/widgets/radar_map.dart';
import 'package:flutter_weather/widgets/rain_outlook_card.dart';
import 'package:flutter_weather/widgets/section_header.dart';
import 'package:flutter_weather/widgets/settings_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'support/fakes.dart';

void main() {
  late FakeWeatherProvider weather;
  late FakeLocationProvider location;
  late FakeSettings settings;
  late FakeAlertsPlatform alerts;
  late FakeWidgetPlatform homeWidget;

  setUp(() {
    BasemapLayer.enabled = false;
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    weather = FakeWeatherProvider();
    location = FakeLocationProvider();
    settings = FakeSettings();
    alerts = FakeAlertsPlatform();
    homeWidget = FakeWidgetPlatform();
  });

  Future<void> pumpApp(
    WidgetTester tester, {
    ThemeMode themeMode = ThemeMode.light,
    double textScale = 1,
    Locale locale = const Locale('en'),
    bool highContrast = false,
  }) async {
    final radar = FakeRadarProvider();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<RadarProvider>.value(value: radar),
          Provider<RainWidgetPlatform>.value(value: homeWidget),
          ChangeNotifierProvider(
            create: (_) => AppUpdateController()..check(),
          ),
          ChangeNotifierProvider(
            create: (_) => RainAlertsController(alerts)..load(),
          ),
          ChangeNotifierProvider(
            create: (_) => HomeViewModel(
              nowcastService: PrecipitationNowcastService(
                radarProvider: radar,
                weatherProvider: weather,
              ),
              locationProvider: location,
              settingsRepository: settings,
              onWeather: homeWidget.show,
            ),
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: locale,
          theme: highContrast
              ? AppTheme.highContrastLightTheme
              : AppTheme.lightTheme,
          darkTheme: highContrast
              ? AppTheme.highContrastDarkTheme
              : AppTheme.darkTheme,
          themeMode: themeMode,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(textScale),
              // The sky and the wind never settle.
              disableAnimations: true,
              highContrast: highContrast,
            ),
            child: child!,
          ),
          home: const HomeScreen(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  /// Lets loads finish. Not pumpAndSettle: a progress indicator never settles.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('offers a newer version until the user says not now', (
    tester,
  ) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      AppUpdateController.channel,
      (_) async => 1060,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        AppUpdateController.channel,
        null,
      ),
    );
    await pumpApp(tester);
    await settle(tester);
    final notice = find.byType(AppUpdateNotice);
    expect(find.text('Update'), findsOneWidget);

    // The end of the page can be read above it.
    final page = tester.state<ScrollableState>(find.byType(Scrollable).first);
    page.position.jumpTo(page.position.maxScrollExtent);
    await tester.pump();
    expect(
      tester.getBottomLeft(find.byType(AttributionFooter)).dy,
      lessThanOrEqualTo(tester.getTopLeft(notice).dy),
    );

    await tester.tap(
      find.descendant(of: notice, matching: find.byTooltip('Not now')),
    );
    await settle(tester);
    expect(find.text('Update'), findsNothing);
  });

  testWidgets('says in words when it rains, and that the radar is missing', (
    tester,
  ) async {
    weather.respond = (lat, lon) async => Result.ok(
          fakeWeather(lat: lat, lon: lon, rain: [0, 0, 0, 3, 3, 0, 0, 0, 0]),
        );
    await pumpApp(tester);
    expect(find.textContaining('Moderate rain from'), findsOneWidget);
    expect(find.textContaining('Dry from about'), findsOneWidget);
    expect(find.text('Radar not available right now'), findsOneWidget);
  });

  testWidgets('the rain comes first, then the forecast, then the rest', (
    tester,
  ) async {
    await pumpApp(tester);

    final tops = [
      for (final part in [
        RainOutlookCard,
        PrecipitationChart,
        RadarMap,
        HourlyForecastList,
        DailyForecastList,
        CurrentConditionsCard,
        AirQualityCard,
      ])
        tester.getTopLeft(find.byType(part)).dy,
    ];
    expect(tops, [...tops]..sort());
  });

  testWidgets('without any weather: retry works', (tester) async {
    weather.respond = (_, _) async => Result.err(Exception('offline'));
    await pumpApp(tester);
    expect(find.text('Could not load the weather'), findsOneWidget);
    expect(find.textContaining('Exception'), findsNothing);

    weather.respond =
        (lat, lon) async => Result.ok(fakeWeather(lat: lat, lon: lon));
    await tester.tap(find.text('Try again'));
    await settle(tester);
    expect(find.textContaining('Dry until at least'), findsOneWidget);
  });

  testWidgets('a refresh keeps the dashboard on screen', (tester) async {
    await pumpApp(tester);
    final gate = Completer<void>();
    weather.respond = (lat, lon) async {
      await gate.future;
      return Result.err(Exception('offline'));
    };
    await tester.tap(find.byTooltip('Refresh'));
    await tester.pump();
    expect(find.byType(RadarMap), findsOneWidget);
    gate.complete();
    await settle(tester);
    expect(find.byType(RadarMap), findsOneWidget);
    expect(find.textContaining('Could not update'), findsOneWidget);
  });

  testWidgets('old weather is not shown as current or dry', (tester) async {
    final old = DateTime.now().toUtc().subtract(const Duration(hours: 5));
    weather.respond = (lat, lon) async => Result.ok(
          fakeWeather(
            lat: lat,
            lon: lon,
            rain: const [],
            updatedAt: old,
            updateFailed: true,
          ),
        );
    await pumpApp(tester);
    expect(find.text('No current rain forecast'), findsOneWidget);
    expect(find.text('CURRENTLY'), findsNothing);
    expect(find.textContaining('WEATHER AT'), findsOneWidget);
  });

  testWidgets('no location: says so and offers a city, before alerts', (
    tester,
  ) async {
    location.location = const ResolvedLocation(
      lat: 52.37,
      lon: 4.9,
      name: 'Amsterdam',
      isFallback: true,
    );
    await pumpApp(tester);
    expect(find.textContaining('location is not available'), findsOneWidget);
    expect(find.text('Turn on'), findsNothing);
    await tester.tap(find.text('Choose a city'));
    await tester.pumpAndSettle();
    expect(find.byType(LocationSearchOverlay), findsOneWidget);
  });

  testWidgets('alerts are offered, and asked for only after a tap', (
    tester,
  ) async {
    alerts.answer = true;
    await pumpApp(tester);
    expect(alerts.asked, 0);
    await tester.ensureVisible(find.text('Turn on'));
    await tester.tap(find.text('Turn on'));
    await settle(tester);
    expect(alerts.started, isTrue);
    expect(find.text('Turn on'), findsNothing);
  });

  testWidgets('refusing notifications tells how to allow them', (tester) async {
    alerts.answer = false;
    await pumpApp(tester);
    await tester.ensureVisible(find.text('Turn on'));
    await tester.tap(find.text('Turn on'));
    await settle(tester);
    expect(find.text('Open system settings'), findsOneWidget);
  });

  group('search', () {
    Future<void> open(WidgetTester tester) async {
      await tester.tap(find.byTooltip('Search'));
      await tester.pumpAndSettle();
    }

    testWidgets('searches once after typing and shows the region', (
      tester,
    ) async {
      await pumpApp(tester);
      await open(tester);
      for (final text in ['G', 'Gr', 'Gro']) {
        await tester.enterText(find.byType(TextField), text);
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pump(LocationSearchOverlay.debounce);
      await tester.pump();
      expect(location.queries, ['Gro']);
      expect(find.text('Nederland'), findsOneWidget);

      await tester.tap(find.text('Groningen'));
      await settle(tester);
      expect(find.byType(LocationSearchOverlay), findsNothing);
      expect(find.text('Groningen'), findsOneWidget);
      expect(settings.selected, groningen);

      await open(tester);
      expect(find.text('RECENT'), findsOneWidget);
    });

    testWidgets('tells no results from a failed search', (tester) async {
      await pumpApp(tester);
      await open(tester);
      location.search = (_) async => const Result.ok([]);
      await tester.enterText(find.byType(TextField), 'Xyz');
      await tester.pump(LocationSearchOverlay.debounce);
      await tester.pump();
      expect(find.text('No places found for “Xyz”'), findsOneWidget);

      location.search = (_) async => Result.err(Exception('offline'));
      await tester.enterText(find.byType(TextField), 'Utr');
      await tester.pump(LocationSearchOverlay.debounce);
      await tester.pump();
      expect(find.textContaining('Search failed'), findsOneWidget);
    });
  });

  testWidgets('screen readers can jump from heading to heading', (tester) async {
    tester.view.physicalSize = const Size(400, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final semantics = tester.ensureSemantics();
    await pumpApp(tester);
    final headers = find.byType(SectionHeader);
    expect(headers, findsWidgets);
    for (var i = 0; i < headers.evaluate().length; i++) {
      // Phones ignore `header`; only a level makes it a heading there.
      expect(tester.getSemantics(headers.at(i)).headingLevel, 2);
    }
    semantics.dispose();
  });

  for (final (mode, highContrast) in [
    (ThemeMode.light, false),
    (ThemeMode.dark, false),
    (ThemeMode.light, true),
    (ThemeMode.dark, true),
  ]) {
    testWidgets('text has enough contrast and labels '
        '($mode${highContrast ? ', high contrast' : ''})', (tester) async {
      tester.view.physicalSize = const Size(400, 2600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final semantics = tester.ensureSemantics();
      await pumpApp(tester, themeMode: mode, highContrast: highContrast);
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      semantics.dispose();
    });
  }

  testWidgets('fits a small phone with double text size in every language', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final locale in AppLocalizations.supportedLocales) {
      await pumpApp(tester, textScale: 2, locale: locale);
      expect(tester.takeException(), isNull, reason: '$locale');
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('first start: explains before asking for the location', (
    tester,
  ) async {
    location.mustAsk = true;
    await pumpApp(tester);
    expect(find.text('When will it rain where you are?'), findsOneWidget);
    expect(location.asked, 0);
    await tester.tap(find.text('Use my location'));
    await settle(tester);
    expect(location.asked, 1);
    expect(find.byType(RadarMap), findsOneWidget);
  });

  testWidgets('drops now are certain only when the radar sees them', (
    tester,
  ) async {
    weather.respond = (lat, lon) async =>
        Result.ok(fakeWeather(rain: [0.2, 0.2, 0.2, 0, 0, 0, 0, 0, 0]));
    await pumpApp(tester);
    expect(find.text('Drizzle possible'), findsOneWidget);
    expect(find.text('Drizzle now'), findsNothing);
  });

  for (final (mode, icons) in [
    (ThemeMode.light, Brightness.dark),
    (ThemeMode.dark, Brightness.light),
  ]) {
    for (final page in ['Search', 'Settings']) {
      testWidgets('$page, ${mode.name}: the status bar can be read', (
        tester,
      ) async {
        await pumpApp(tester, themeMode: mode);
        expect(SystemChrome.latestStyle?.statusBarIconBrightness, icons);
        await tester.tap(find.byTooltip(page));
        await tester.pumpAndSettle();
        expect(find.byType(AppBar), findsOneWidget);
        expect(SystemChrome.latestStyle?.statusBarIconBrightness, icons);
      });
    }
  }

  testWidgets('US units are a setting', (tester) async {
    Finder now(String temperature) => find.descendant(
      of: find.byType(RainOutlookCard),
      matching: find.text(temperature),
    );
    await pumpApp(tester);
    expect(now('8°'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await settle(tester);
    homeWidget.shown.clear();
    await tester.tap(find.text('Imperial'));
    await settle(tester);
    expect(homeWidget.shown, hasLength(1), reason: 'it has the units too');
    await tester.tap(find.byTooltip('Close'));
    await settle(tester);
    expect(now('46°'), findsOneWidget);
    expect(find.textContaining(' in/h'), findsOneWidget);
    expect(settings.imperial, isTrue);
  });

  testWidgets('snow later is called snow, a small chance is only possible', (
    tester,
  ) async {
    final now = DateTime.now().toUtc();
    final hour = DateTime.utc(now.year, now.month, now.day, now.hour);
    weather.respond = (lat, lon) async => Result.ok(
          fakeWeather(rain: [0, 0, 0, 1, 1, 0, 0, 0, 0]).copyWith(
            hourly: HourlyForecast(
              times: [for (var i = 0; i < 48; i++) hour.add(Duration(hours: i))],
              temperatures: List.filled(48, 0),
              weatherCodes: List.filled(48, 71),
              rainChances: List.filled(48, 12),
            ),
          ),
        );
    await pumpApp(tester);
    expect(find.textContaining('Light snow possible from'), findsOneWidget);
  });

  testWidgets('the home screen widget gets the weather on the dashboard', (
    tester,
  ) async {
    await pumpApp(tester);
    await tester.pumpAndSettle();
    expect(homeWidget.shown, isNotEmpty);
  });

  testWidgets('the settings add the home screen widget where that works', (
    tester,
  ) async {
    await pumpApp(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();
    expect(find.text('Add home screen widget'), findsNothing);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();

    homeWidget.supported = true;
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add home screen widget'));
    expect(homeWidget.added, 1);
  });

  testWidgets('a part can be hidden, moved and brought back', (tester) async {
    // The whole settings page.
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 3000);
    addTearDown(tester.view.reset);
    double top(Type part) => tester.getTopLeft(find.byType(part)).dy;

    await pumpApp(tester);
    expect(top(HourlyForecastList), lessThan(top(DailyForecastList)));
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await settle(tester);

    await tester.tap(find.text('Air quality'));
    await settle(tester);
    expect(find.byType(AirQualityCard), findsNothing);
    expect(settings.layout.hidden, {DashboardSection.airQuality});

    // The handle of the 24 hours, to below the 14 days.
    final drag = await tester.startGesture(
      tester.getCenter(find.byIcon(Icons.drag_handle).at(2)),
    );
    for (var i = 0; i < 7; i++) {
      await drag.moveBy(const Offset(0, 10));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await drag.up();
    await settle(tester);
    expect(settings.layout.order.sublist(2, 4), [
      DashboardSection.daily,
      DashboardSection.hourly,
    ]);
    expect(top(HourlyForecastList), greaterThan(top(DailyForecastList)));

    await tester.tap(find.text('Restore the original page'));
    await settle(tester);
    expect(settings.layout, const DashboardLayout());
    expect(find.byType(AirQualityCard), findsOneWidget);
    expect(top(HourlyForecastList), lessThan(top(DailyForecastList)));
  });

  testWidgets('a part can be dragged after holding its handle', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 3000);
    addTearDown(tester.view.reset);
    await pumpApp(tester);
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await settle(tester);

    final drag = await tester.startGesture(
      tester.getCenter(find.byIcon(Icons.drag_handle).first),
    );
    await tester.pump(const Duration(seconds: 1));
    for (var i = 0; i < 7; i++) {
      await drag.moveBy(const Offset(0, 10));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await drag.up();
    await settle(tester);
    expect(settings.layout, const DashboardLayout().moved(0, 1));
  });

  testWidgets('a part can be moved with only the keyboard', (tester) async {
    // A small phone, so the parts are not all on the screen.
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    addTearDown(tester.view.reset);
    await pumpApp(tester, locale: const Locale('de'), textScale: 2);
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await settle(tester);

    Future<void> press(LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await settle(tester);
    }

    Finder handle(String part) => find.descendant(
      of: find.ancestor(
        of: find.text(part, skipOffstage: false),
        matching: find.byWidgetPredicate(
          (widget) => widget is Material && widget.key is GlobalKey,
          skipOffstage: false,
        ),
      ),
      matching: find.byIcon(Icons.drag_handle, skipOffstage: false),
      skipOffstage: false,
    );
    bool hasFocus(String part) =>
        Focus.of(tester.element(handle(part))).hasPrimaryFocus;

    Future<void> choose(String action) async {
      await press(LogicalKeyboardKey.enter);
      final item = find.text(action);
      for (var i = 0; i < 4; i++) {
        if (Focus.of(tester.element(item)).hasPrimaryFocus) break;
        await press(LogicalKeyboardKey.arrowDown);
      }
      await press(LogicalKeyboardKey.enter);
      expect(item, findsNothing);
    }

    void expectFocusOn(String part) {
      expect(hasFocus(part), isTrue);
      final rect = tester.getRect(handle(part));
      expect(rect.top, greaterThanOrEqualTo(0));
      expect(rect.bottom, lessThanOrEqualTo(568));
    }

    const part = 'Regendiagramm';
    for (var i = 0; i < 30 && !hasFocus(part); i++) {
      await press(LogicalKeyboardKey.tab);
    }
    expectFocusOn(part);

    await choose('Nach unten verschieben');
    expect(settings.layout, const DashboardLayout().moved(0, 1));
    expectFocusOn(part);
    await choose('Nach unten verschieben');
    expect(settings.layout, const DashboardLayout().moved(0, 2));
    expectFocusOn(part);
    await choose('Nach oben verschieben');
    expect(settings.layout, const DashboardLayout().moved(0, 1));
    expectFocusOn(part);
    await choose('An das Ende verschieben');
    expect(settings.layout, const DashboardLayout().moved(0, 6));
    expectFocusOn(part);
    await choose('An den Anfang verschieben');
    expect(settings.layout, const DashboardLayout());
    expectFocusOn(part);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the first part cannot go up and the last cannot go down', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 3000);
    addTearDown(tester.view.reset);
    await pumpApp(tester);
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await settle(tester);

    for (final (handle, disabled) in [
      (0, ['Move to the start', 'Move up']),
      (3, <String>[]),
      (6, ['Move down', 'Move to the end']),
    ]) {
      await tester.tap(find.byIcon(Icons.drag_handle).at(handle));
      await settle(tester);
      expect([
        for (final item in tester.widgetList<MenuItemButton>(
          find.byType(MenuItemButton),
        ))
          if (!item.enabled) (item.child! as Text).data,
      ], disabled);
      // Back closes only the menu.
      await tester.binding.handlePopRoute();
      await settle(tester);
      expect(find.byType(MenuItemButton), findsNothing);
      expect(find.byType(SettingsDialog), findsOneWidget);
    }
  });

  testWidgets('a screen reader stays on the part that it moves', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 3000);
    addTearDown(tester.view.reset);
    await pumpApp(tester);
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await settle(tester);

    // One node with the name, the place, the menu and the list's own actions.
    const up = CustomSemanticsAction(label: 'Move up');
    const down = CustomSemanticsAction(label: 'Move down');
    const toStart = CustomSemanticsAction(label: 'Move to the start');
    const toEnd = CustomSemanticsAction(label: 'Move to the end');
    SemanticsFinder row(String label) => find.semantics.byLabel(label);
    expect(
      row('Rain chart, 1 of 7'),
      isSemantics(
        isButton: true,
        hasTapAction: true,
        customActions: [down, toEnd],
      ),
    );

    final focused = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<Object?>(
      SystemChannels.accessibility,
      (message) async {
        if (message case {'type': 'focus', 'nodeId': final id}) focused.add(id);
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger
          .setMockDecodedMessageHandler<Object?>(
            SystemChannels.accessibility,
            null,
          ),
    );
    tester.semantics.customAction(row('Rain chart, 1 of 7'), down);
    await settle(tester);
    expect(settings.layout, const DashboardLayout().moved(0, 1));
    final moved = row('Rain chart, 2 of 7');
    expect(
      moved,
      isSemantics(customActions: [toStart, up, down, toEnd]),
    );
    expect(focused, [moved.evaluate().single.id]);

    // The same from the menu. As a route it would hide the page from the screen
    // reader until it is gone, and the request would come too early.
    focused.clear();
    tester.semantics.tap(moved);
    await settle(tester);
    expect(row('Rain chart, 2 of 7'), findsOne);
    tester.semantics.tap(row('Move down'));
    await settle(tester);
    expect(settings.layout, const DashboardLayout().moved(0, 2));
    expect(focused, [row('Rain chart, 3 of 7').evaluate().single.id]);
    semantics.dispose();
  });

  testWidgets('with every part hidden, the rain in words is still there', (
    tester,
  ) async {
    settings.layout = DashboardLayout(hidden: DashboardSection.values.toSet());
    await pumpApp(tester);
    expect(find.byType(RainOutlookCard), findsOneWidget);
    expect(find.text('Turn on'), findsOneWidget);
    for (final part in [PrecipitationChart, RadarMap, DailyForecastList]) {
      expect(find.byType(part), findsNothing);
    }
  });

  testWidgets('the radar is controlled from the card that the map is on', (
    tester,
  ) async {
    final controls = find.byType(RadarControls);
    Finder controlsIn(Type part) =>
        find.descendant(of: find.byType(part), matching: controls);
    await pumpApp(tester);
    expect(controls, findsOneWidget);
    expect(controlsIn(PrecipitationChart), findsOneWidget);
    final map = tester.state(find.byType(RadarMap));

    final model = tester.element(find.byType(HomeScreen)).read<HomeViewModel>();
    await model.setDashboardLayout(const DashboardLayout().moved(1, 4));
    await settle(tester);
    expect(controls, findsOneWidget);
    expect(controlsIn(RadarMap), findsOneWidget);
    expect(
      tester.state(find.byType(RadarMap)),
      same(map),
      reason: 'a new map would load its images again',
    );

    await model.setDashboardLayout(
      const DashboardLayout(hidden: {DashboardSection.radarMap}),
    );
    await settle(tester);
    expect(controls, findsNothing);
  });
}
