import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_weather/domain/models/weather_models.dart';

void main() {
  group('AirQuality pattern matching', () {
    test('level matches relational ranges correctly', () {
      AirQualityLevel level(int aqi) =>
          AirQuality(aqi: aqi, pm2_5: 5, ozone: 20).level;

      expect(level(10), AirQualityLevel.good);
      expect(level(20), AirQualityLevel.good);
      expect(level(21), AirQualityLevel.fair);
      expect(level(40), AirQualityLevel.fair);
      expect(level(41), AirQualityLevel.moderate);
      expect(level(60), AirQualityLevel.moderate);
      expect(level(61), AirQualityLevel.poor);
      expect(level(80), AirQualityLevel.poor);
      expect(level(81), AirQualityLevel.veryPoor);
      expect(level(150), AirQualityLevel.veryPoor);
    });
  });

  test('a missing value gives no air quality, not an error', () {
    final json = {'european_aqi': 21, 'pm2_5': 6.1, 'ozone': 55};
    expect(AirQuality.tryParse(json)?.aqi, 21);
    expect(AirQuality.tryParse({...json, 'ozone': null}), isNull);
    expect(AirQuality.tryParse({}), isNull);
  });
}
