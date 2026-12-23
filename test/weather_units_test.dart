import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_weather/l10n/l10n.dart';
import 'package:flutter_weather/utils/weather_units.dart';

void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));

  test('the device region picks the units', () {
    expect(
      WeatherUnits.forLocale(const Locale('en', 'US')),
      WeatherUnits.imperial,
    );
    expect(
      WeatherUnits.forLocale(const Locale('en', 'GB')),
      WeatherUnits.metric,
    );
    expect(WeatherUnits.forLocale(const Locale('nl')), WeatherUnits.metric);
  });

  test('rain is in mm or inches', () {
    expect(WeatherUnits.metric.rainRate(l10n, 2.54), '2.5 mm/h');
    expect(WeatherUnits.imperial.rainRate(l10n, 2.54), '0.10 in/h');
    String legend(WeatherUnits units) => [
      0.1,
      0.3,
      1.0,
      3.0,
      10.0,
      30.0,
    ].map((v) => units.rainStep(l10n, v)).join(' ');
    expect(legend(WeatherUnits.metric), '0.1 0.3 1 3 10 30');
    expect(legend(WeatherUnits.imperial), '0.004 0.01 0.04 0.12 0.39 1.2');
  });
}
