import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../constants/knmi_radar_constants.dart';
import '../controllers/app_update_controller.dart';
import '../controllers/radar_controller.dart';
import '../controllers/rain_alerts_controller.dart';
import '../domain/models/dashboard_layout.dart';
import '../domain/models/radar_frame.dart';
import '../domain/models/radar_fusion.dart';
import '../domain/models/weather_models.dart';
import '../l10n/l10n.dart';
import '../providers/radar_provider.dart';
import '../utils/clock_format.dart';
import '../view_models/home_view_model.dart';
import '../widgets/air_quality_card.dart';
import '../widgets/app_update_notice.dart';
import '../widgets/attribution_footer.dart';
import '../widgets/current_conditions_card.dart';
import '../widgets/forecast_widgets.dart';
import '../widgets/knmi_warning_card.dart';
import '../widgets/location_search_overlay.dart';
import '../widgets/notice_card.dart';
import '../widgets/precipitation_chart.dart';
import '../widgets/radar_map.dart';
import '../widgets/rain_outlook_card.dart';
import '../widgets/settings_dialog.dart';
import '../widgets/severe_alert_card.dart';
import '../widgets/sun_tile.dart';

/// Dashboard screen.
///
/// All dependencies are read from the surrounding `Provider` (composed in
/// `main.dart`). The screen owns short-lived UI state only:
///   * a [RadarController] driving the radar animation
///   * a polling [Timer] for background reloads
///   * a clock [Timer], because the texts say how far away the rain is
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  final RadarController _radarController = RadarController();
  Timer? _pollingTimer;
  Timer? _clockTimer;
  HomeViewModel? _viewModel;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    final vm = context.read<HomeViewModel>();
    _viewModel = vm;
    vm.addListener(_syncRadarFrames);
    vm.loadDashboard.execute(null);
    _pollingTimer = Timer.periodic(
      KnmiRadarConstants.dashboardPollInterval,
      (_) {
        if (_isVisible) vm.poll();
      },
    );
    _clockTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      setState(() {});
      _radarController.followNow(clock.now());
      if (_isVisible) vm.pollIfIncomplete();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pollingTimer?.cancel();
    _clockTimer?.cancel();
    _viewModel?.removeListener(_syncRadarFrames);
    _radarController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      setState(() {});
      _viewModel?.poll();
      _radarController.followNow(clock.now());
      // The user may come back from the system's notification settings.
      context.read<RainAlertsController>().load();
      context.read<AppUpdateController>().check();
    }
  }

  /// No requests for a page nobody sees; a resume polls at once.
  bool get _isVisible => switch (WidgetsBinding.instance.lifecycleState) {
    AppLifecycleState.hidden ||
    AppLifecycleState.paused ||
    AppLifecycleState.detached => false,
    _ => true,
  };

  List<RadarFrame> _syncedFrames = const [];

  /// Radar frames arrive after the dashboard is already showing, once the
  /// radar provider has answered. Hand new ones to the animation as they come,
  /// keeping previous frames only while a reload is still in flight.
  void _syncRadarFrames() {
    final vm = _viewModel;
    // Without the map there is no button to stop it.
    if (vm?.dashboardLayout.shows(DashboardSection.radarMap) == false) {
      _radarController.pause();
    }
    final frames = vm?.radarFrames ?? const <RadarFrame>[];
    if (frames.isEmpty && vm?.weatherData != null && vm?.isRadarLoading == true) {
      return;
    }
    if (listEquals(frames, _syncedFrames)) return;
    _syncedFrames = frames;
    _radarController.updateFrames(frames, now: clock.now());
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<HomeViewModel>();
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: (isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
          .copyWith(
            statusBarColor: Colors.transparent,
            systemNavigationBarColor: Colors.transparent,
          ),
      child: Scaffold(
        // The dashboard scrolls on under the notice, and its end stays above it.
        extendBody: true,
        bottomNavigationBar: const AppUpdateNotice(),
        body: SafeArea(
          // The dashboard scrolls under the home indicator.
          bottom: false,
          child: ListenableBuilder(
            listenable: vm.loadDashboard,
            builder: (context, _) {
              if (vm.isInitialLoading) return _buildLoading(context, vm);
              if (vm.needsLocationChoice) return _buildWelcome(context, vm);
              final weather = vm.weatherData;
              return weather == null
                  ? _buildError(context, vm)
                  : _buildDashboard(context, vm, weather);
            },
          ),
        ),
      ),
    );
  }

  Widget _buildLoading(BuildContext context, HomeViewModel vm) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 16),
            if (vm.currentLocationName case final name?) ...[
              Text(
                name,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 4),
            ],
            Text(
              vm.isResolvingLocation
                  ? context.l10n.findingLocation
                  : context.l10n.loadingWeather,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  /// The first start: why the app wants the location, before it asks.
  Widget _buildWelcome(BuildContext context, HomeViewModel vm) => _buildMessage(
    context,
    icon: Icons.umbrella,
    title: context.l10n.welcomeTitle,
    message: context.l10n.welcomeMessage,
    actionLabel: context.l10n.useMyLocation,
    onAction: vm.resetToGps,
  );

  Widget _buildError(BuildContext context, HomeViewModel vm) => _buildMessage(
    context,
    icon: Icons.cloud_off,
    title: context.l10n.weatherErrorTitle,
    message: context.l10n.weatherErrorMessage,
    actionLabel: context.l10n.retry,
    onAction: vm.refresh,
  );

  /// A full screen message with one action, or choosing a city instead.
  Widget _buildMessage(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String message,
    required String actionLabel,
    required VoidCallback onAction,
  }) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 48, color: theme.colorScheme.primary),
            const SizedBox(height: 16),
            Text(
              title,
              style: theme.textTheme.titleLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 24),
            FilledButton(onPressed: onAction, child: Text(actionLabel)),
            const SizedBox(height: 8),
            TextButton(
              onPressed: _showSearchOverlay,
              child: Text(l10n.chooseCity),
            ),
          ],
        ),
      ),
    );
  }

  /// From this width cards stand next to each other.
  static const double _wideWidth = 700;

  Widget _buildDashboard(
    BuildContext context,
    HomeViewModel vm,
    WeatherData weather,
  ) {
    final refreshing = vm.loadDashboard.running || vm.isUserRefreshPending;
    final radarProvider = context.read<RadarProvider>();
    final hasPointNowcast = radarProvider.hasPointNowcast(
      weather.current.lat,
      weather.current.lon,
    );

    return RefreshIndicator(
      onRefresh: vm.refresh,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          16,
          8,
          16,
          16 + MediaQuery.paddingOf(context).bottom,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildHeader(context, vm, refreshing: refreshing),
            const SizedBox(height: 12),
            for (final notice in _buildNotices(context, vm, weather)) ...[
              notice,
              const SizedBox(height: 12),
            ],
            RainOutlookCard(
              weather: weather,
              units: vm.units,
              isRadarLoading: vm.isRadarLoading && hasPointNowcast,
            ),
            ..._buildSections(
              context,
              vm,
              weather,
              alertsOffer: _buildAlertsOffer(context, vm),
            ),
            const AttributionFooter(),
          ],
        ),
      ),
    );
  }

  /// The parts that the user wants to see, in their order, with the space above
  /// each. The [alertsOffer] comes after the rain at the top.
  List<Widget> _buildSections(
    BuildContext context,
    HomeViewModel vm,
    WeatherData weather, {
    required Widget? alertsOffer,
  }) {
    final now = clock.now().toUtc();
    final isWide = MediaQuery.sizeOf(context).width >= _wideWidth;
    final today = weather.daily.detailsOn(now);
    final sections = [
      for (final section in vm.dashboardLayout.visible)
        if (switch (section) {
          DashboardSection.airQuality => weather.airQuality != null,
          DashboardSection.sun => today.sunPath != null,
          _ => true,
        })
          section,
    ];
    final map = sections.indexOf(DashboardSection.radarMap);
    // One card: the chart, and under it the map that it moves.
    final isMapBelowChart =
        map > 0 && sections[map - 1] == DashboardSection.rainChart;
    final radarProvider = context.read<RadarProvider>();

    Widget partOf(DashboardSection section) => switch (section) {
      DashboardSection.rainChart => PrecipitationChart(
        forecast: weather.minutely,
        units: vm.units,
        controller: _radarController,
        localNow: weather.localNow,
        utcOffset: weather.utcOffset,
        isRadarLoading: vm.isRadarLoading,
        hasPointNowcast: radarProvider.hasPointNowcast(
          weather.current.lat,
          weather.current.lon,
        ),
        outlookTitle: weatherOutlookTitle(context, weather),
        movesRadar: isMapBelowChart,
      ),
      DashboardSection.radarMap => RadarMap(
        lat: weather.current.lat,
        lon: weather.current.lon,
        controller: _radarController,
        provider: radarProvider,
        isLoading: vm.isRadarLoading && vm.radarFrames.isEmpty,
        utcOffset: weather.utcOffset,
        units: vm.units,
        onUseOwnKey: () => _showSettings(showsKey: true),
        isTall: isWide,
        isBelowChart: isMapBelowChart,
      ),
      DashboardSection.hourly => HourlyForecastList(
        forecast: weather.hourlyFrom(now),
        utcOffset: weather.utcOffset,
        localNow: weather.localNow,
        units: vm.units,
      ),
      DashboardSection.daily => DailyForecastList(
        forecast: weather.dailyFrom(now),
        utcOffset: weather.utcOffset,
        units: vm.units,
      ),
      DashboardSection.conditions => CurrentConditionsCard(
        current: weather.current,
        heading: _conditionsHeading(context, weather),
        units: vm.units,
        today: today,
        radarMmPerHour: weather.minutely.isRadar
            ? weather.minutely.intensityAt(now)
            : null,
      ),
      DashboardSection.airQuality => AirQualityCard(
        airQuality: weather.airQuality!,
      ),
      DashboardSection.sun => SunTile(
        path: today.sunPath!,
        utcOffset: weather.utcOffset,
        nowUtc: now,
        isSouthern: weather.current.lat < 0,
      ),
    };

    /// Small enough to stand next to each other on a wide screen.
    bool isSmall(DashboardSection? section) =>
        section == DashboardSection.airQuality ||
        section == DashboardSection.sun;

    final widgets = <Widget>[];
    var offer = alertsOffer;
    void addOffer() {
      if (offer case final card?) {
        widgets.addAll([const SizedBox(height: 12), card]);
      }
      offer = null;
    }

    DashboardSection? above;
    for (var i = 0; i < sections.length; i++) {
      final section = sections[i];
      final isRain =
          section == DashboardSection.rainChart ||
          section == DashboardSection.radarMap;
      if (!isRain) addOffer();
      if (section != DashboardSection.radarMap || !isMapBelowChart) {
        widgets.add(SizedBox(height: _spaceBetween(above, section)));
      }
      final next = sections.elementAtOrNull(i + 1);
      // The key keeps what is open, and the radar images, when parts move.
      if (isWide && isSmall(section) && isSmall(next)) {
        widgets.add(
          IntrinsicHeight(
            key: ValueKey(section),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                Expanded(child: partOf(section)),
                Expanded(child: partOf(next!)),
              ],
            ),
          ),
        );
        above = next;
        i++;
      } else {
        widgets.add(
          KeyedSubtree(key: ValueKey(section), child: partOf(section)),
        );
        above = section;
      }
    }
    addOffer();
    return widgets;
  }

  /// Less between cards than around a part with its heading above the card.
  static double _spaceBetween(DashboardSection? above, DashboardSection below) {
    bool isForecast(DashboardSection? section) =>
        section == DashboardSection.hourly || section == DashboardSection.daily;
    return isForecast(above) ||
            isForecast(below) ||
            below == DashboardSection.conditions
        ? 24
        : 12;
  }

  Widget _buildHeader(
    BuildContext context,
    HomeViewModel vm, {
    required bool refreshing,
  }) {
    final theme = Theme.of(context);
    // Next to the buttons a name in large text would not fit.
    final isLargeText = MediaQuery.textScalerOf(context).scale(10) > 13;
    final title = Align(
      alignment: Alignment.centerLeft,
      child: Semantics(
        button: true,
        hint: context.l10n.changeLocation,
        child: InkWell(
          onTap: _showSearchOverlay,
          borderRadius: BorderRadius.circular(12),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  vm.useGps && !vm.usingFallbackLocation
                      ? Icons.near_me
                      : Icons.location_city,
                  semanticLabel: vm.useGps && !vm.usingFallbackLocation
                      ? context.l10n.currentLocation
                      : context.l10n.chosenCity,
                  size: 22,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    _locationTitle(context, vm),
                    maxLines: isLargeText ? 3 : 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const Icon(Icons.expand_more, size: 28),
              ],
            ),
          ),
        ),
      ),
    );
    final buttons = [
      IconButton(
        tooltip: context.l10n.refresh,
        onPressed: refreshing ? null : vm.refresh,
        icon: refreshing
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.refresh),
      ),
      IconButton(
        tooltip: context.l10n.search,
        icon: const Icon(Icons.search),
        onPressed: _showSearchOverlay,
      ),
      IconButton(
        tooltip: context.l10n.settings,
        icon: const Icon(Icons.settings_outlined),
        onPressed: _showSettings,
      ),
    ];
    return isLargeText
        ? Column(
            children: [
              Row(mainAxisAlignment: MainAxisAlignment.end, children: buttons),
              title,
            ],
          )
        : Row(children: [Expanded(child: title), ...buttons]);
  }

  /// What the user should know before reading the weather, most urgent first.
  List<Widget> _buildNotices(
    BuildContext context,
    HomeViewModel vm,
    WeatherData weather,
  ) {
    final l10n = context.l10n;
    final nowUtc = clock.now().toUtc();
    final warnings = weather.activeWarnings(nowUtc);
    final alert = weather.alert;
    final showLocalAlert =
        alert != null &&
        !warnings.any((w) => w.coversLocalAlertAt(alert.kind, nowUtc));
    return [
      for (final warning in warnings)
        KnmiWarningCard(
          key: ValueKey(warning.id),
          warning: warning,
          utcOffset: weather.utcOffset,
        ),
      if (showLocalAlert) SevereAlertCard(alert: alert),
      if (vm.updateFailed)
        NoticeCard(
          icon: Icons.cloud_off,
          isWarning: true,
          message: l10n.updateFailedNotice(_updateTime(context, weather)),
          actions: [TextButton(onPressed: vm.refresh, child: Text(l10n.retry))],
        ),
      if (vm.usingFallbackLocation)
        NoticeCard(
          icon: Icons.location_off,
          message: l10n.locationUnavailable(vm.currentLocationName ?? ''),
          actions: [
            // The app checks again when the user comes back.
            if (!kIsWeb)
              TextButton(
                onPressed: Geolocator.openAppSettings,
                child: Text(l10n.openSystemSettings),
              ),
            TextButton(
              onPressed: _showSearchOverlay,
              child: Text(l10n.chooseCity),
            ),
          ],
        ),
    ];
  }

  /// Offers rain alerts, or `null` when the user has decided. Comes after the
  /// rain itself: the answer goes before the question.
  Widget? _buildAlertsOffer(BuildContext context, HomeViewModel vm) {
    final l10n = context.l10n;
    final alerts = context.watch<RainAlertsController>();
    // Alerts need a real place first.
    if (vm.usingFallbackLocation || alerts.status != RainAlertsStatus.offered) {
      return null;
    }
    return NoticeCard(
      icon: Icons.notifications_outlined,
      message: l10n.rainAlertsOffer,
      actions: [
        TextButton(onPressed: alerts.turnOff, child: Text(l10n.notNow)),
        TextButton(
          onPressed: () => _turnOnAlerts(alerts),
          child: Text(l10n.rainAlertsTurnOn),
        ),
      ],
    );
  }

  Future<void> _turnOnAlerts(RainAlertsController alerts) async {
    await alerts.turnOn();
    if (!mounted || alerts.status != RainAlertsStatus.blocked) return;
    // The offer is gone now, so say why there will be no alerts.
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 8),
        content: Text(context.l10n.rainAlertsBlocked),
        action: SnackBarAction(
          label: context.l10n.openSystemSettings,
          onPressed: Geolocator.openAppSettings,
        ),
      ),
    );
  }

  String _updateTime(BuildContext context, WeatherData weather) {
    final now = clock.now().toUtc();
    return ClockFormat.of(
      context,
    ).at(weather.updatedAt ?? now, utcOffset: weather.utcOffset, nowUtc: now);
  }

  /// "Currently", or the time of the weather when it is over an hour old.
  String _conditionsHeading(BuildContext context, WeatherData weather) {
    final updatedAt = weather.updatedAt;
    final isOld =
        updatedAt != null &&
        clock.now().toUtc().difference(updatedAt) > const Duration(hours: 1);
    return isOld
        ? context.l10n.weatherAsOf(_updateTime(context, weather))
        : context.l10n.currentlyHeading;
  }

  /// The place name, or a translated name when the app has none of its own.
  String _locationTitle(BuildContext context, HomeViewModel vm) {
    final name = vm.currentLocationName;
    if (name == null) {
      return vm.isResolvingLocation
          ? context.l10n.findingLocation
          : context.l10n.currentLocation;
    }
    return vm.usingFallbackLocation
        ? context.l10n.fallbackLocationName(name)
        : name;
  }

  void _showSettings({bool showsKey = false}) {
    showGeneralDialog<void>(
      context: context,
      transitionBuilder: (context, animation, _, child) =>
          FadeTransition(opacity: animation, child: child),
      pageBuilder: (context, _, _) => SettingsDialog(showsKey: showsKey),
    );
  }

  void _showSearchOverlay() {
    showGeneralDialog<void>(
      context: context,
      transitionBuilder: (context, animation, _, child) =>
          FadeTransition(opacity: animation, child: child),
      pageBuilder: (context, _, _) => const LocationSearchOverlay(),
    );
  }
}
