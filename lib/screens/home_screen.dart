import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../constants/knmi_radar_constants.dart';
import '../controllers/radar_controller.dart';
import '../l10n/l10n.dart';
import '../models/radar_frame.dart';
import '../providers/radar_provider.dart';
import '../view_models/home_view_model.dart';
import '../widgets/air_quality_card.dart';
import '../widgets/attribution_footer.dart';
import '../widgets/current_conditions_card.dart';
import '../widgets/forecast_widgets.dart';
import '../widgets/location_search_overlay.dart';
import '../widgets/precipitation_chart.dart';
import '../widgets/radar_map.dart';
import '../widgets/severe_alert_card.dart';

/// Dashboard screen.
///
/// All dependencies are read from the surrounding `Provider` (composed in
/// `main.dart`). The screen owns short-lived UI state only:
///   * a [RadarController] driving the radar animation
///   * a polling [Timer] for background reloads
///   * a listener that prints command errors as a `SnackBar`
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  final RadarController _radarController = RadarController();
  Timer? _pollingTimer;
  HomeViewModel? _viewModel;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    final vm = context.read<HomeViewModel>();
    _viewModel = vm;
    vm.addListener(_syncRadarFrames);
    vm.loadDashboard.addListener(_onLoadDashboardChanged);
    vm.loadDashboard.execute(null);
    _pollingTimer = Timer.periodic(
      KnmiRadarConstants.dashboardBackgroundPollInterval,
      (_) => vm.loadDashboard.execute(null),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pollingTimer?.cancel();
    _viewModel?.removeListener(_syncRadarFrames);
    _viewModel?.loadDashboard.removeListener(_onLoadDashboardChanged);
    _radarController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _viewModel?.loadDashboard.execute(null);
    }
  }

  List<RadarFrame> _syncedFrames = const [];

  /// Radar frames arrive after the dashboard is already showing, once KNMI
  /// has answered. Hand new ones to the animation as they come, and clear the
  /// animation only when switching locations (when weatherData is cleared).
  void _syncRadarFrames() {
    final frames = _viewModel?.radarFrames ?? const <RadarFrame>[];
    if (frames.isEmpty && _viewModel?.weatherData != null) return;
    if (listEquals(frames, _syncedFrames)) return;
    _syncedFrames = frames;
    _radarController.updateFrames(frames, initialTime: DateTime.now().toUtc());
  }

  /// Surface transient dashboard load errors as a snackbar.
  void _onLoadDashboardChanged() {
    final vm = _viewModel;
    if (vm == null) return;

    if (vm.loadDashboard.error) {
      final err = vm.loadDashboard.errorObject;
      vm.loadDashboard.clearResult();
      final messenger = ScaffoldMessenger.maybeOf(context);
      messenger?.showSnackBar(
        SnackBar(content: Text(context.l10n.loadFailed('$err'))),
      );
    }
  }

  /// User-initiated refresh.
  void _refreshFromUser() {
    context.read<HomeViewModel>().refresh();
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<HomeViewModel>();
    final radarProvider = context.read<RadarProvider>();

    return Scaffold(
      body: SafeArea(
        child: ListenableBuilder(
          listenable: vm.loadDashboard,
          builder: (context, _) {
            if (vm.isInitialLoading) {
              final status = vm.isResolvingLocation
                  ? context.l10n.findingLocation
                  : context.l10n.loadingWeather;
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24.0),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const CircularProgressIndicator(),
                      const SizedBox(height: 16),
                      if (vm.currentLocationName != null) ...[
                        Text(
                          vm.currentLocationName!,
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w600),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 4),
                      ],
                      Text(
                        status,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
              );
            }
            final data = vm.weatherData;
            if (data == null) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24.0),
                  child: Text(
                    context.l10n.weatherLoadFailed(
                      '${vm.loadDashboard.errorObject ?? context.l10n.unknownError}',
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
              );
            }
            return _buildDashboard(context, vm, radarProvider);
          },
        ),
      ),
    );
  }

  Widget _buildDashboard(
    BuildContext context,
    HomeViewModel vm,
    RadarProvider radarProvider,
  ) {
    final weather = vm.weatherData!;
    final loading = vm.loadDashboard.running;
    final refreshing = loading || vm.isUserRefreshPending;

    return RefreshIndicator(
      onRefresh: () => context.read<HomeViewModel>().refresh(),
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4.0),
              child: Row(
                children: [
                  Image.asset('assets/images/logo.png', height: 40),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Semantics(
                        button: true,
                        label: context.l10n.changeLocation,
                        child: InkWell(
                          onTap: () => _showSearchOverlay(context),
                          borderRadius: BorderRadius.circular(12),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(
                                  child: Text(
                                    _locationTitle(context, vm),
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context)
                                        .textTheme
                                        .headlineLarge
                                        ?.copyWith(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 28,
                                        ),
                                  ),
                                ),
                                const Icon(Icons.expand_more, size: 28),
                                if (loading) ...[
                                  const SizedBox(width: 8),
                                  const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: context.l10n.searchLocation,
                    icon: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Theme.of(context)
                            .colorScheme
                            .surfaceContainerHighest,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.search, size: 20),
                    ),
                    onPressed: () => _showSearchOverlay(context),
                  ),
                  IconButton(
                    tooltip: context.l10n.knmiApiKeyTitle,
                    icon: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Theme.of(context)
                            .colorScheme
                            .surfaceContainerHighest,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.settings, size: 20),
                    ),
                    onPressed: _showKnmiSettingsDialog,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            if (weather.alert != null) ...[
              SevereAlertCard(alert: weather.alert!),
              const SizedBox(height: 16),
            ],
            Stack(
              children: [
                RadarMap(
                  lat: weather.current.lat,
                  lon: weather.current.lon,
                  controller: _radarController,
                  provider: radarProvider,
                  isLoading: vm.isRadarLoading && vm.radarFrames.isEmpty,
                ),
                Positioned(
                  top: 4,
                  right: 4,
                  child: IconButton(
                    tooltip: context.l10n.refresh,
                    onPressed: refreshing ? null : _refreshFromUser,
                    style: IconButton.styleFrom(
                      backgroundColor: Theme.of(
                        context,
                      ).colorScheme.surfaceContainerHighest,
                      disabledBackgroundColor: Theme.of(
                        context,
                      ).colorScheme.surfaceContainerHighest,
                    ),
                    icon: refreshing
                        ? SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Theme.of(context).colorScheme.primary,
                            ),
                          )
                        : const Icon(Icons.refresh, size: 20),
                  ),
                ),
              ],
            ),
            PrecipitationChart(
              forecast: weather.minutely,
              controller: _radarController,
              localNow: weather.localNow,
              utcOffset: weather.utcOffset,
              isRadarLoading: vm.isRadarLoading,
            ),
            const SizedBox(height: 32),
            CurrentConditionsCard(
              current: weather.current,
            ),
            const SizedBox(height: 32),
            HourlyForecastList(
              forecast: weather.hourly,
              utcOffset: weather.utcOffset,
              localNow: weather.localNow,
            ),
            const SizedBox(height: 32),
            DailyForecastList(
              forecast: weather.daily,
              utcOffset: weather.utcOffset,
            ),
            if (weather.airQuality != null) ...[
              const SizedBox(height: 32),
              AirQualityCard(airQuality: weather.airQuality!),
            ],
            const SizedBox(height: 8),
            const AttributionFooter(),
          ],
        ),
      ),
    );
  }

  /// The place name, or a translated name when the app has none of its own.
  String _locationTitle(BuildContext context, HomeViewModel vm) {
    final name = vm.currentLocationName;
    if (name == null) return context.l10n.currentLocation;
    return vm.usingFallbackLocation
        ? context.l10n.fallbackLocationName(name)
        : name;
  }

  void _showSearchOverlay(BuildContext context) {
    final vm = context.read<HomeViewModel>();
    showGeneralDialog(
      context: context,
      barrierColor: Colors.black12,
      barrierDismissible: true,
      barrierLabel: context.l10n.search,
      transitionDuration: const Duration(milliseconds: 300),
      pageBuilder: (context, animation, secondaryAnimation) {
        return ChangeNotifierProvider.value(
          value: vm,
          child: const LocationSearchOverlay(),
        );
      },
    );
  }

  Future<void> _showKnmiSettingsDialog() async {
    final vm = context.read<HomeViewModel>();
    final l10n = context.l10n;
    final scaffoldMessenger = ScaffoldMessenger.of(context);
    final currentKey = vm.knmiApiKey ?? '';
    final controller = TextEditingController(text: currentKey);
    var saveError = '';
    const requestKeyUrl = 'https://developer.dataplatform.knmi.nl/apis/';

    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setState) {
            return AlertDialog(
              title: Text(l10n.knmiApiKeyTitle),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(l10n.knmiApiKeyExplanation),
                    const SizedBox(height: 6),
                    Text(l10n.knmiApiKeyHowTo),
                    const SizedBox(height: 8),
                    TextButton.icon(
                      onPressed: () => launchUrl(
                        Uri.parse(requestKeyUrl),
                        mode: LaunchMode.externalApplication,
                      ),
                      icon: const Icon(Icons.open_in_new, size: 16),
                      label: Text(l10n.knmiOpenApisPage),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: controller,
                      decoration: InputDecoration(
                        labelText: l10n.knmiApiKeyTitle,
                        hintText: l10n.knmiApiKeyHint,
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    if (saveError.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        saveError,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                ListenableBuilder(
                  listenable: vm.updateKnmiApiKey,
                  builder: (context, _) {
                    final saving = vm.updateKnmiApiKey.running;
                    return Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        TextButton(
                          onPressed: saving
                              ? null
                              : () => Navigator.of(dialogContext).pop(),
                          child: Text(l10n.cancel),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          onPressed: saving
                              ? null
                              : () async {
                                  final key = controller.text.trim();
                                  await vm.updateKnmiApiKey.execute(
                                    key.isEmpty ? null : key,
                                  );
                                  if (!mounted) return;
                                  if (vm.updateKnmiApiKey.completed) {
                                    if (dialogContext.mounted) {
                                      Navigator.of(dialogContext).pop();
                                    }
                                    scaffoldMessenger.showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          key.isEmpty
                                              ? l10n.knmiAnonymousAccess
                                              : l10n.knmiApiKeySaved,
                                        ),
                                      ),
                                    );
                                  } else if (vm.updateKnmiApiKey.error) {
                                    setState(() {
                                      saveError = l10n.knmiApiKeySaveFailed(
                                        '${vm.updateKnmiApiKey.errorObject}',
                                      );
                                    });
                                  }
                                },
                          child: saving
                              ? SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.onPrimary,
                                  ),
                                )
                              : Text(l10n.save),
                        ),
                      ],
                    );
                  },
                ),
              ],
            );
          },
        );
      },
    );

    controller.dispose();
  }
}
