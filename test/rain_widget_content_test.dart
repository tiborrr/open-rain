import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_weather/domain/models/weather_models.dart';
import 'package:flutter_weather/l10n/l10n.dart';
import 'package:flutter_weather/services/rain_widget_content.dart';
import 'package:flutter_weather/utils/clock_format.dart';
import 'package:flutter_weather/utils/radar_palette.dart';
import 'package:flutter_weather/utils/rain_outlook_text.dart';
import 'package:flutter_weather/utils/weather_units.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'support/fakes.dart';

void main() {
  setUpAll(initializeDateFormatting);

  final start = DateTime.utc(2026, 12, 23, 14);
  DateTime at(int minutes) => start.add(Duration(minutes: minutes));
  final l10n = lookupAppLocalizations(const Locale('en'));
  final clock = ClockFormat.forDevice('en', alwaysUse24Hour: true);

  /// Radar weather in 5-minute steps from 14:00 UTC, 15:00 at the place.
  WeatherData weather(List<double> mmPerHour) => fakeWeather().copyWith(
    utcOffset: const Duration(hours: 1),
    updatedAt: start,
    minutely: MinutelyForecast(
      times: [for (var i = 0; i < mmPerHour.length; i++) at(i * 5)],
      precipitation: mmPerHour,
      isRadar: true,
      issuedAt: start,
    ),
  );

  Map<String, Object?> content(
    WeatherData weather, {
    DateTime? now,
    WeatherUnits units = WeatherUnits.metric,
  }) => rainWidgetContent(
    l10n: l10n,
    clock: clock,
    units: units,
    weather: weather,
    placeName: 'Utrecht',
    nowUtc: now ?? start,
  );

  List<Map<String, Object?>> list(Map<String, Object?> content, String key) =>
      (content[key]! as List).cast<Map<String, Object?>>();

  test('the text changes by itself when the rain starts and stops', () {
    final widget = content(weather([0, 0, 1, 1, 0, 0, 0, 0]));
    expect(
      [for (final t in list(widget, 'texts')) (t['kind'], t['title'])],
      [
        ('rainLater', 'Light rain from 15:10'),
        ('rainNow', 'Light rain now'),
        ('dry', 'Dry until at least 15:40'),
        ('unknown', l10n.rainOutlookUnknown),
        ('unknown', l10n.rainOutlookUnknown),
      ],
    );
    expect(rainWidgetChanges(widget), [
      start,
      at(10),
      at(20),
      at(40),
      at(60),
    ], reason: 'after an hour the temperature goes away');
    expect(widget['place'], 'Utrecht');
    expect(widget['updated'], '15:00');
    expect(
      [for (final t in list(widget, 'texts')) t['detail']],
      [
        'Dry from about 15:20',
        'Dry from about 15:20',
        '',
        l10n.rainOutlookUnknownDetail,
        l10n.rainOutlookUnknownDetail,
      ],
      reason: 'no more than the title needs',
    );
  });

  test('the temperature is in the units of the app, until it is old', () {
    final rain = weather(List.filled(24, 0));
    List<Object?> shown(WeatherUnits units, String key) => [
      for (final t in list(content(rain, units: units), 'texts'))
        if (t['kind'] == 'dry') t[key],
    ];

    expect(shown(WeatherUnits.metric, 'temperature'), ['8°', '']);
    expect(shown(WeatherUnits.metric, 'temperatureLabel'), ['8°C', '']);
    expect(shown(WeatherUnits.imperial, 'temperature'), ['46°', '']);
    expect(rainWidgetChanges(content(rain)), contains(at(60)));
  });

  test('says what the app says at every moment', () {
    final rain = weather([0, 0.2, 0.2, 0.2, 1, 3, 12, 0, 0, 0, 0, 1, 1, 0]);
    final texts = list(content(rain), 'texts');
    for (var minute = 0; minute < 70; minute++) {
      final now = at(minute);
      final shown = texts.lastWhere(
        (t) => (t['from']! as int) <= now.millisecondsSinceEpoch,
      );
      final app = RainOutlookText.of(l10n, clock, rain, nowUtc: now);
      expect(
        (shown['title'], shown['detail']),
        (app.title, app.brief),
        reason: '$minute minutes later',
      );
    }
  });

  test('the widget does not promise dry weather before another shower', () {
    final texts = list(
      content(weather([1, 1, 0, 0, 0, 0, 1, 1, 0, 0])),
      'texts',
    );
    expect(texts.first['detail'], 'Until about 15:10');
  });

  test('drops around the rain are told once', () {
    String detail(List<double> mmPerHour) => RainOutlookText.of(
      l10n,
      clock,
      weather(mmPerHour),
      nowUtc: start,
    ).detail;

    expect(
      detail([0.2, 0.2, 0.2, 0.2, 1, 0.2, 0.2, 0.2, 0.2]),
      'A few drops already · Until about 15:25',
    );
    expect(
      detail([0.2, 0.2, 0.2, 0.2, 1, 0.2, 0.2, 0.2, 0.2, 1, 0, 0, 0]),
      'A few drops before that and 15:25–15:45, then light rain until 15:50',
    );
  });

  test('snow that comes later is not called rain', () {
    // Not in the past: the type of what fell then is that of the current weather.
    final now = DateTime.utc(2100, 12, 23, 14);
    String detail({required int code, required int chance, int hour = 1}) =>
        RainOutlookText.of(
          l10n,
          clock,
          fakeWeather().copyWith(
            minutely: MinutelyForecast(
              times: [
                for (var i = 0; i < 12; i++) now.add(Duration(minutes: 5 * i)),
              ],
              precipitation: List.filled(12, 0),
              isRadar: true,
            ),
            hourly: HourlyForecast(
              times: [for (var h = 0; h < 4; h++) now.add(Duration(hours: h))],
              temperatures: List.filled(4, 1),
              weatherCodes: List.filled(4, code),
              rainChances: [for (var h = 0; h < 4; h++) h < hour ? 0 : chance],
            ),
          ),
          nowUtc: now,
        ).detail;

    expect(detail(code: 73, chance: 80), 'Snow likely after 15:00 (80%)');
    expect(
      detail(code: 73, chance: 80, hour: 2),
      'Snow likely from 16:00 (80%)',
    );
    expect(
      detail(code: 73, chance: 30, hour: 2),
      'Next chance of snow: 16:00 (30%)',
    );
    expect(detail(code: 63, chance: 80), 'Rain likely after 15:00 (80%)');
  });

  test('an old forecast is never dry', () {
    final texts = list(content(weather([0, 0]), now: at(60)), 'texts');
    expect(texts.single['kind'], 'unknown');
  });

  test('the bars start now, and too little to notice has none', () {
    final widget = content(weather([5, 0, 0.05, 0.2, 3, 0]), now: at(6));
    final heights = [
      for (final b in list(widget, 'bars')) (b['height']! as num).toDouble(),
    ];
    expect(heights, hasLength(5));
    expect(heights.take(2), everyElement(0));
    expect(heights[2], inExclusiveRange(0, heights[3]));
    expect(heights[3], lessThanOrEqualTo(1));
  });

  test('hours are on the clock of the place', () {
    final hours = list(content(weather(List.filled(13, 1))), 'hours');
    expect([for (final h in hours) h['label']], ['15:00', '15:30', '16:00']);
  });

  test('levels match the chart scale for light and heavy rain', () {
    final lightLevels = list(content(weather([0, 0.8, 0.8, 0])), 'levels');
    expect([for (final l in lightLevels) l['label']], ['Light', 'Moderate']);
    final lightHeights = [
      for (final l in lightLevels) (l['height']! as num).toDouble(),
    ];
    expect(lightHeights[0], inExclusiveRange(0, lightHeights[1]));
    expect(lightHeights[1], lessThan(1));

    final moderateLevels = list(content(weather([0, 3.0, 3.0, 0])), 'levels');
    expect(
      [for (final l in moderateLevels) l['label']],
      ['Light', 'Moderate', 'Heavy'],
    );
    final moderateHeights = [
      for (final l in moderateLevels) (l['height']! as num).toDouble(),
    ];
    expect(moderateHeights[0], inExclusiveRange(0, moderateHeights[1]));
    expect(moderateHeights[1], inExclusiveRange(0, moderateHeights[2]));
    expect(moderateHeights[2], lessThan(1));
  });

  test('the chart has the colours of the map', () {
    const palette = RadarPalette.dark;
    for (final peak in [0.8, 3.0, 60.0]) {
      final widget = content(weather([0, peak, peak, 0]));
      final colors = list(widget, 'colors');
      final heights = [
        for (final c in colors) (c['height']! as num).toDouble(),
      ];
      expect(heights.first, 0, reason: 'no gap at the baseline');
      expect(heights, [...heights]..sort());
      expect(heights.last, lessThan(1));

      int colorAt(num height) =>
          colors.lastWhere((c) => (c['height']! as num) <= height)['color']!
              as int;
      final bar = list(widget, 'bars')[1]['height']! as num;
      expect(colorAt(bar), palette.colorOf(peak).toARGB32(), reason: '$peak');
      for (final level in list(widget, 'levels')) {
        expect(level['color'], colorAt(level['height']! as num));
      }
    }
  });
}
