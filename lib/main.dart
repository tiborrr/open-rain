
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'controllers/app_update_controller.dart';
import 'controllers/rain_alerts_controller.dart';
import 'data/repositories/settings_repository.dart';
import 'domain/repositories/weather_repository.dart';
import 'l10n/l10n.dart';
import 'providers/radar_provider.dart';
import 'screens/home_screen.dart';
import 'services/composite_radar_provider.dart';
import 'services/knmi_service.dart';
import 'services/knmi_warnings_service.dart';
import 'services/location_service.dart';
import 'services/open_meteo_service.dart';
import 'services/opera_radar_service.dart';
import 'services/precipitation_nowcast_service.dart';
import 'services/rain_alerts_platform.dart';
import 'services/rain_notification_service.dart';
import 'services/rain_widget_platform.dart';
import 'services/rain_widget_service.dart';
import 'theme.dart';
import 'utils/cache_store.dart';
import 'utils/knmi_api_key_store.dart';
import 'view_models/home_view_model.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  CacheStore().prune().ignore();
  const rainWidget = RainWidgetService();
  rainWidget.initialize().ignore();
  final persistedKnmiApiKey = await KnmiApiKeyStore.load();

  runApp(
    MyApp(
      rainNotifications: RainNotificationService(),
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
    this.rainWidget = const RainWidgetService(),
  });

  final RainAlertsPlatform rainNotifications;
  final RainWidgetPlatform rainWidget;
  final String? persistedKnmiApiKey;

  @override
  Widget build(BuildContext context) {
    final weatherProvider = OpenMeteoService();
    // Only a key the user saved in the settings is used; without one the radar
    // uses KNMI's anonymous access. In the UK and Ireland (including London),
    // OperaRadarService serves static EUMETNET OPERA paletted PNGs and 2-hour
    // optical-flow forecast frames. Never build a key into the app: it is
    // public, so anyone could extract it.
    final radarProvider = CompositeRadarProvider(
      primary: KNMIService(wmsApiKey: persistedKnmiApiKey),
      fallback: OperaRadarService(),
    );
    final warningsProvider = KnmiWarningsService();
    final nowcastService = PrecipitationNowcastService(
      radarProvider: radarProvider,
      weatherProvider: weatherProvider,
      warningsProvider: warningsProvider,
    );
    final locationService = LocationService();

    final settingsRepository = SharedPreferencesSettingsRepository();

    return MultiProvider(
      providers: [
        Provider<WeatherRepository>.value(value: weatherProvider),
        Provider<RadarProvider>.value(value: radarProvider),
        Provider<PrecipitationNowcastService>.value(value: nowcastService),
        Provider<LocationProvider>.value(value: locationService),
        Provider<SettingsRepository>.value(value: settingsRepository),
        Provider<RainWidgetPlatform>.value(value: rainWidget),
        ChangeNotifierProvider<AppUpdateController>(
          create: (_) => AppUpdateController()..check(),
        ),
        ChangeNotifierProvider<RainAlertsController>(
          create: (_) => RainAlertsController(
            rainNotifications,
            onMoved: rainWidget.refresh,
          )..load(),
        ),
        ChangeNotifierProvider<HomeViewModel>(
          create: (context) => HomeViewModel(
            nowcastService: nowcastService,
            locationProvider: locationService,
            settingsRepository: settingsRepository,
            radarProvider: radarProvider,
            onLocationResolved: context.read<RainAlertsController>().showPlace,
            onWeather: rainWidget.show,
          ),
        ),
      ],
      child: MaterialApp(
        title: 'Open Rain',
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: AppTheme.lightTheme,
        darkTheme: AppTheme.darkTheme,
        highContrastTheme: AppTheme.highContrastLightTheme,
        highContrastDarkTheme: AppTheme.highContrastDarkTheme,
        builder: (context, child) => ColoredBox(
          color: Theme.of(context).colorScheme.surface,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1000),
              child: child ?? const SizedBox.shrink(),
            ),
          ),
        ),
        home: const HomeScreen(),
        debugShowCheckedModeBanner: false,
      ),
    );
  }
}
