import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_weather/utils/rain_intensity_scale.dart';

void main() {
  group('RainIntensityScale', () {
    test('no rain sits on the baseline, negative values too', () {
      expect(RainIntensityScale.toChartY(0), 0);
      expect(RainIntensityScale.toChartY(-1), 0);
    });

    test('fromChartY inverts toChartY', () {
      for (final mm in [0.0, 0.1, 0.7, 2.5, 10.0, 42.0]) {
        expect(
          RainIntensityScale.fromChartY(RainIntensityScale.toChartY(mm)),
          closeTo(mm, 1e-9),
        );
      }
    });

    test('levels rise in order and all fit under the default top', () {
      final maxY = RainIntensityScale.maxChartY(0);
      var previous = 0.0;
      for (final level in RainIntensity.values) {
        final y = RainIntensityScale.toChartY(level.minMmPerHour);
        expect(y, greaterThan(previous));
        expect(y, lessThan(maxY));
        previous = y;
      }
    });

    test('top grows with a downpour beyond the default', () {
      expect(
        RainIntensityScale.maxChartY(5),
        RainIntensityScale.maxChartY(0),
      );
      expect(
        RainIntensityScale.maxChartY(60),
        greaterThan(RainIntensityScale.toChartY(60)),
      );
    });
  });
}
