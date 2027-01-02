import 'dart:async';
import 'dart:math' as math;

import 'package:clock/clock.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_weather/domain/models/weather_models.dart';
import 'package:flutter_weather/l10n/app_localizations_en.dart';
import 'package:flutter_weather/screens/home_screen.dart';
import 'package:flutter_weather/services/rain_notification_service.dart';
import 'package:flutter_weather/utils/rain_intensity_scale.dart';
import 'package:flutter_weather/view_models/home_view_model.dart';
import 'package:flutter_weather/widgets/attribution_footer.dart';
import 'package:flutter_weather/widgets/current_conditions_card.dart';
import 'package:flutter_weather/widgets/forecast_widgets.dart';
import 'package:flutter_weather/widgets/knmi_warning_card.dart';
import 'package:flutter_weather/widgets/open_umbrella.dart';
import 'package:flutter_weather/widgets/rain_outlook_card.dart';
import 'package:flutter_weather/widgets/severe_alert_card.dart';
import 'package:flutter_weather/widgets/sky_backdrop.dart';
import 'package:flutter_weather/widgets/weather_glyph.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'support/canned_weather.dart';
import 'support/whole_app.dart';

/// Leaves the whole app open for an hour, in every weather, and checks every
/// minute what must always be true. Every other test and screenshot shows a
/// single moment, so they cannot see that something stands still.
///
/// A new rule goes in [_expectSoundPage]: it then holds for every weather.
void main() {
  setUp(setUpWholeApp);

  for (final weather in CannedWeather.values) {
    if (weather == CannedWeather.offline) continue; // no page to look at

    testWidgets('the page stays right for an hour in ${weather.name}', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 4000); // the whole page
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        CannedApp(weather, rainNotifications: RainNotificationService()),
      );
      // Not longer: the page must not wait for KNMI.
      await runFor(tester, const Duration(seconds: 5));
      expect(find.byType(RainOutlookCard), findsOne);
      // The details of today must stay right too.
      await tester.tap(
        find
            .descendant(
              of: find.byType(DailyForecastList),
              matching: find.byType(InkWell),
            )
            .first,
      );

      // Between two pumps too, so not by looking at the page.
      final model = tester
          .element(find.byType(HomeScreen))
          .read<HomeViewModel>();
      var wasEmptied = false;
      model.addListener(() => wasEmptied |= model.weatherData == null);

      // Every minute: the data is new every five, which hides a page that
      // stands still in between.
      for (var minutes = 0; minutes <= 60; minutes++) {
        _expectSoundPage(tester, weather, '$minutes minutes on');
        if (minutes == 30) await tester.tap(find.byIcon(Icons.refresh));
        if (minutes == 45) {
          // The same place as a chosen city, which the app loads differently.
          unawaited(
            model.setManualLocation(utrecht.lat, utrecht.lon, 'Utrecht'),
          );
        }
        await runFor(
          tester,
          const Duration(minutes: 1),
          step: const Duration(seconds: 15),
        );
      }
      expect(wasEmptied, isFalse, reason: 'new data replaces the old at once');
      await closeWholeApp(tester);
    });
  }

  testWidgets('the page stays right when a new day starts', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 4000);
    addTearDown(tester.view.reset);
    final testClock = clock;
    // 23:50 in Utrecht.
    final shift = DateTime.utc(2027, 1, 1, 22, 50).difference(testClock.now());
    await withClock(Clock(() => testClock.now().add(shift)), () async {
      await tester.pumpWidget(
        CannedApp(
          CannedWeather.rain,
          rainNotifications: RainNotificationService(),
        ),
      );
      await runFor(tester, const Duration(seconds: 5));
      for (var minutes = 0; minutes <= 20; minutes++) {
        _expectSoundPage(tester, CannedWeather.rain, '$minutes minutes on');
        await runFor(
          tester,
          const Duration(minutes: 1),
          step: const Duration(seconds: 15),
        );
      }
      await closeWholeApp(tester);
    });
  });

  testWidgets('the page stays right for an hour in London', (tester) async {
    setUpWholeApp(place: london, name: 'London');
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 4000);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      CannedApp(
        CannedWeather.thunderstorm,
        rainNotifications: RainNotificationService(),
      ),
    );
    await runFor(tester, const Duration(seconds: 5));
    expect(find.byType(RainOutlookCard), findsOne);
    expect(find.byIcon(Icons.play_arrow), findsOne);
    expect(find.text('Amber warning'), findsOne);

    for (var minutes = 0; minutes <= 60; minutes += 5) {
      _expectSoundPage(
        tester,
        CannedWeather.thunderstorm,
        'London $minutes minutes on',
      );
      await runFor(
        tester,
        const Duration(minutes: 5),
        step: const Duration(seconds: 30),
      );
    }
    await closeWholeApp(tester);
  });
}

void _expectSoundPage(WidgetTester tester, CannedWeather weather, String when) {
  final l10n = AppLocalizationsEn();
  final chart = tester.widget<LineChart>(find.byType(LineChart)).data;
  final conditions = tester.widget<CurrentConditionsCard>(
    find.byType(CurrentConditionsCard),
  );
  final sky = tester.widget<SkyBackdrop>(find.byType(SkyBackdrop)).scene;
  // Nobody walks in the rain with a closed umbrella.
  expect(
    find.byType(OpenUmbrella),
    sky.falling == null ||
            sky.hasOnlyDrops ||
            sky.falling == PrecipitationType.snow
        ? findsNothing
        : findsOne,
  );
  final texts = [
    for (final text in tester.widgetList<Text>(find.byType(Text))) ?text.data,
    for (final glyph in tester.widgetList<WeatherGlyph>(
      find.byType(WeatherGlyph),
    ))
      ?glyph.semanticLabel,
    for (final icon in tester.widgetList<Icon>(find.byType(Icon)))
      ?icon.semanticLabel,
  ];
  final headline = tester
      .widget<Text>(find.byKey(RainOutlookCard.titleKey))
      .data!;

  // "Drizzle already, then drizzle" reads as a mistake.
  final outlookTexts = tester
      .widgetList<Text>(
        find.descendant(
          of: find.byType(RainOutlookCard),
          matching: find.byType(Text),
        ),
      )
      .map((text) => text.data ?? '')
      .join(' ');
  expect(
    'drizzle'.allMatches(outlookTexts.toLowerCase()).length,
    lessThan(2),
    reason: '"$outlookTexts" repeats itself, $when',
  );

  expect(
    clock
        .now()
        .difference(DateTime.fromMillisecondsSinceEpoch(chart.minX.toInt()))
        .inSeconds,
    inInclusiveRange(-60, 120),
    reason: 'the rain chart starts at now, $when',
  );

  final footerTexts = find
      .descendant(
        of: find.byType(AttributionFooter),
        matching: find.byType(Text),
      )
      .evaluate()
      .map((e) => (e.widget as Text).data)
      .whereType<String>()
      .toSet();
  // Labels that say rain for everything that falls, plus provider names.
  final general = {l10n.currentRainLabel, l10n.rainAlertsOffer, ...footerTexts};
  final wrong = weather.fallsAs == CannedFall.snow ? 'rain' : 'snow';
  expect(
    texts.where((t) => t.toLowerCase().contains(wrong) && !general.contains(t)),
    isEmpty,
    reason: 'no $wrong in ${weather.name}, $when',
  );

  expect(
    sky.falling != null && !sky.hasOnlyDrops,
    headline.endsWith(' now') && !headline.contains('Drizzle'),
    reason: 'rain or snow in the sky, but "$headline", $when',
  );

  // What the chart shows at "now" also falls in the sky, if only a few drops.
  final mmNow = tester
      .widget<RainOutlookCard>(find.byType(RainOutlookCard))
      .weather
      .minutely
      .intensityAt(clock.now().toUtc());
  expect(
    sky.falling != null,
    (mmNow ?? 0) >= RainIntensity.dropsMinMmPerHour,
    reason: '$mmNow mm/h now, $when',
  );

  if (texts.contains(l10n.noRainExpected)) {
    expect(headline, startsWith('Dry'), reason: 'as the chart says, $when');
  }
  // Without the radar, "Currently" is about the last 15 minutes.
  if (conditions.radarMmPerHour case final mmPerHour?) {
    final isRainNow = headline.endsWith(' now') && !headline.contains('Drizzle');
    expect(
      isRainNow,
      RainIntensity.isRain(mmPerHour),
      reason: '"$headline" with $mmPerHour mm/h now, $when',
    );
    if (isRainNow) {
      expect(sky.falling, switch (weather.fallsAs) {
        CannedFall.snow => PrecipitationType.snow,
        CannedFall.freezingRain => PrecipitationType.ice,
        _ => PrecipitationType.rain,
      }, reason: 'the sky shows what falls, $when');
    }
  }

  // The icon of a day is the worst of its parts.
  final days = tester
      .widget<DailyForecastList>(find.byType(DailyForecastList))
      .forecast;
  // Just after midnight the data can still start with yesterday. The list does
  // not show a day that is over.
  final firstDay = days.times.indexWhere(
    (day) => day.add(const Duration(days: 1)).isAfter(clock.now()),
  );
  expect(firstDay, isNonNegative, reason: 'there is a today, $when');
  expect(
    find.descendant(
      of: find.byType(DailyForecastList),
      matching: find.text(l10n.today),
    ),
    findsOne,
    reason: 'the list starts with today, $when',
  );
  for (var i = firstDay; i < days.times.length; i++) {
    final codes = days.partsAt(i).map((part) => part.weatherCode);
    expect(codes, isNotEmpty, reason: 'day $i has parts, $when');
    expect(
      days.weatherCodes[i],
      codes.reduce(math.max),
      reason: 'day $i agrees with its parts $codes, $when',
    );
  }

  // No expired KNMI warning is shown, and official KNMI warnings replace
  // duplicate generic alerts for the same hazard.
  final warningCards = tester.widgetList<KnmiWarningCard>(
    find.byType(KnmiWarningCard),
  );
  for (final card in warningCards) {
    expect(
      card.warning.isCurrentAt(clock.now().toUtc()),
      isTrue,
      reason: 'expired KNMI warning shown, $when',
    );
  }
  final localAlerts = tester.widgetList<SevereAlertCard>(
    find.byType(SevereAlertCard),
  );
  for (final alertCard in localAlerts) {
    expect(
      warningCards.any(
        (w) => w.warning.coversLocalAlertAt(
          alertCard.alert.kind,
          clock.now().toUtc(),
        ),
      ),
      isFalse,
      reason: 'duplicate local alert alongside KNMI warning, $when',
    );
  }

  expectNoOverlap(tester, reason: when);
}
