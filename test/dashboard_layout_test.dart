import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_weather/domain/models/dashboard_layout.dart';

void main() {
  test('nothing saved, or something unreadable, is the normal page', () {
    for (final json in [null, 'x', 3, <String, Object>{}, {'order': 1}]) {
      expect(DashboardLayout.fromJson(json).isDefault, isTrue, reason: '$json');
    }
  });

  test('a part that is new comes after the one it normally follows', () {
    final layout = DashboardLayout.fromJson({
      'order': ['sun', 'daily', 'gone', 'rainChart', 'hourly', 'sun'],
      'hidden': ['sun', 'gone'],
    });
    expect(layout.order, [
      DashboardSection.sun,
      DashboardSection.daily,
      DashboardSection.conditions,
      DashboardSection.airQuality,
      DashboardSection.rainChart,
      DashboardSection.radarMap,
      DashboardSection.hourly,
    ]);
    expect(layout.hidden, {DashboardSection.sun});
  });

  test('a hidden part comes back where it was', () {
    final hidden = const DashboardLayout().withVisible(
      DashboardSection.hourly,
      visible: false,
    );
    expect(hidden.visible, isNot(contains(DashboardSection.hourly)));
    expect(
      hidden.withVisible(DashboardSection.hourly, visible: true).isDefault,
      isTrue,
    );
  });
}
