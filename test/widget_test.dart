import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_weather/main.dart';
import 'package:flutter_weather/services/rain_notification_service.dart';
import 'package:material_ui/material_ui.dart';

void main() {

  testWidgets('App compiles and renders initial loading state', (WidgetTester tester) async {
    await tester.pumpWidget(
      MyApp(
        rainNotifications: RainNotificationService(),
        persistedKnmiApiKey: null,
      ),
    );
    // The app starts in loading/initial state — a progress indicator and
    // status label are shown.
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Finding your location…'), findsOneWidget);
  });

  testWidgets('HomeScreen respects system insets via SafeArea', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(
          padding: EdgeInsets.only(top: 48, bottom: 34),
        ),
        child: MyApp(
          rainNotifications: RainNotificationService(),
          persistedKnmiApiKey: null,
        ),
      ),
    );

    expect(find.byType(SafeArea), findsWidgets);
  });
}
