import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_weather/domain/models/weather_models.dart';

void main() {
  group('AirQuality pattern matching', () {
    test('status matches relational ranges correctly', () {
      expect(AirQuality(aqi: 10, pm2_5: 5, ozone: 20).status, 'Good');
      expect(AirQuality(aqi: 20, pm2_5: 5, ozone: 20).status, 'Good');
      expect(AirQuality(aqi: 21, pm2_5: 5, ozone: 20).status, 'Fair');
      expect(AirQuality(aqi: 40, pm2_5: 5, ozone: 20).status, 'Fair');
      expect(AirQuality(aqi: 41, pm2_5: 5, ozone: 20).status, 'Moderate');
      expect(AirQuality(aqi: 60, pm2_5: 5, ozone: 20).status, 'Moderate');
      expect(AirQuality(aqi: 61, pm2_5: 5, ozone: 20).status, 'Poor');
      expect(AirQuality(aqi: 80, pm2_5: 5, ozone: 20).status, 'Poor');
      expect(AirQuality(aqi: 81, pm2_5: 5, ozone: 20).status, 'Very Poor');
      expect(AirQuality(aqi: 150, pm2_5: 5, ozone: 20).status, 'Very Poor');
    });

    test('recommendation matches relational ranges correctly', () {
      expect(
        AirQuality(aqi: 15, pm2_5: 5, ozone: 20).recommendation,
        'Perfect for outdoor activities.',
      );
      expect(
        AirQuality(aqi: 35, pm2_5: 5, ozone: 20).recommendation,
        'Enjoy your outdoor time.',
      );
      expect(
        AirQuality(aqi: 55, pm2_5: 5, ozone: 20).recommendation,
        'Sensitive groups should reduce exertion.',
      );
      expect(
        AirQuality(aqi: 75, pm2_5: 5, ozone: 20).recommendation,
        'Consider moving activities indoors.',
      );
      expect(
        AirQuality(aqi: 95, pm2_5: 5, ozone: 20).recommendation,
        'Stay indoors and keep windows closed.',
      );
    });
  });
}
