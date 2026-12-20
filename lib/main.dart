import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'data/repositories/settings_repository.dart';
import 'providers/radar_provider.dart';
import 'providers/weather_provider.dart';
import 'screens/home_screen.dart';
import 'services/knmi_service.dart';
import 'services/location_service.dart';
import 'services/open_meteo_service.dart';
import 'services/precipitation_nowcast_service.dart';
import 'services/rain_notification_service.dart';
import 'theme.dart';
import 'utils/env.dart';
import 'utils/knmi_api_key_store.dart';
import 'view_models/home_view_model.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarIconBrightness: Brightness.dark,
    ),
  );
  final persistedKnmiApiKey = await KnmiApiKeyStore.load();

  // Rain alerts: initialize eagerly so the background task is scheduled on
  // first launch and notification permissions are requested as part of the
  // cold start. Any failure is logged but must not block the UI.
  final rainNotifications = RainNotificationService();
  try {
    await rainNotifications.initialize();
  } catch (e, st) {
    debugPrint('Failed to initialize rain notifications: $e\n$st');
  }

  runApp(
    MyApp(
      rainNotifications: rainNotifications,
      persistedKnmiApiKey: persistedKnmiApiKey,
    ),
  );
}

/// App composition root.
///
/// Following the Flutter architecture guide, dependency wiring lives at the
/// app root rather than inside individual screens. Services are constructed
/// once, repositories close over them, and the view-model is provided to the
/// widget tree. `Provider.value` is used for already-constructed instances;
/// the view-model uses `ChangeNotifierProvider` so its `dispose` runs when
/// the tree is torn down.
class MyApp extends StatelessWidget {
  const MyApp({
    super.key,
    required this.rainNotifications,
    required this.persistedKnmiApiKey,
  });

  final RainNotificationService rainNotifications;
  final String? persistedKnmiApiKey;

  @override
  Widget build(BuildContext context) {
    final weatherProvider = OpenMeteoService();
    final persistedKnmiKey = _effectiveKnmiApiKey(
      envKey: Env.knmiWmsApiKey,
      persistedKey: persistedKnmiApiKey,
    );
    final radarProvider = KNMIService(
      wmsApiKey: persistedKnmiKey,
    );
    final nowcastService = PrecipitationNowcastService(
      radarProvider: radarProvider,
      weatherProvider: weatherProvider,
    );
    final locationService = LocationService();

    final settingsRepository = SharedPreferencesSettingsRepository();

    return MultiProvider(
      providers: [
        Provider<WeatherProvider>.value(value: weatherProvider),
        Provider<RadarProvider>.value(value: radarProvider),
        Provider<PrecipitationNowcastService>.value(value: nowcastService),
        Provider<LocationProvider>.value(value: locationService),
        Provider<SettingsRepository>.value(value: settingsRepository),
        Provider<RainNotificationService>.value(value: rainNotifications),
        ChangeNotifierProvider<HomeViewModel>(
          create: (_) => HomeViewModel(
            nowcastService: nowcastService,
            locationProvider: locationService,
            settingsRepository: settingsRepository,
            radarProvider: radarProvider,
            onLocationResolved: (lat, lon) => rainNotifications.reportLocation(
              lat: lat,
              lon: lon,
            ),
          ),
        ),
      ],
      child: MaterialApp(
        title: 'Open Rain',
        theme: AppTheme.lightTheme,
        builder: (context, child) => Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1000),
            child: child ?? const SizedBox.shrink(),
          ),
        ),
        home: const HomeScreen(),
        debugShowCheckedModeBanner: false,
      ),
    );
  }

  static String? _effectiveKnmiApiKey({
    required String? envKey,
    required String? persistedKey,
  }) {
    final normalizedPersisted = persistedKey?.trim();
    if (normalizedPersisted != null && normalizedPersisted.isNotEmpty) {
      return normalizedPersisted;
    }
    final normalizedEnv = envKey?.trim();
    if (normalizedEnv == null || normalizedEnv.isEmpty) return null;
    return normalizedEnv;
  }
}
