import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../controllers/rain_alerts_controller.dart';
import '../l10n/l10n.dart';
import '../services/rain_check_runner.dart';
import '../services/rain_widget_platform.dart';
import '../utils/clock_format.dart';
import '../utils/weather_units.dart';
import '../view_models/home_view_model.dart';

/// Rain alerts and the optional KNMI key.
class SettingsDialog extends StatefulWidget {
  const SettingsDialog({super.key, this.showsKey = false});

  /// Opens the part with the KNMI key, which few people need.
  final bool showsKey;

  @override
  State<SettingsDialog> createState() => _SettingsDialogState();
}

class _SettingsDialogState extends State<SettingsDialog> {
  static const _requestKeyUrl = 'https://developer.dataplatform.knmi.nl/apis/';

  late final HomeViewModel _viewModel = context.read<HomeViewModel>();
  late final TextEditingController _keyController = TextEditingController(
    text: _viewModel.knmiApiKey ?? '',
  );

  bool _hidesKey = true;

  @override
  void dispose() {
    _keyController.dispose();
    super.dispose();
  }

  Future<void> _saveKey() async {
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final key = _keyController.text.trim();
    await _viewModel.updateKnmiApiKey.execute(key.isEmpty ? null : key);
    if (!mounted || !_viewModel.updateKnmiApiKey.completed) return;
    navigator.pop();
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          key.isEmpty ? l10n.knmiAnonymousAccess : l10n.knmiApiKeySaved,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      title: Text(l10n.settings),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const _RainAlertsSetting(),
            const _UnitsSetting(),
            const _WidgetSetting(),
            const Divider(height: 32),
            ExpansionTile(
              title: Text(l10n.knmiApiKeyTitle),
              initiallyExpanded: widget.showsKey,
              tilePadding: EdgeInsets.zero,
              childrenPadding: const EdgeInsets.only(bottom: 8),
              expandedCrossAxisAlignment: CrossAxisAlignment.start,
              shape: const Border(),
              children: _knmiKey(l10n),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.close),
        ),
      ],
    );
  }

  List<Widget> _knmiKey(AppLocalizations l10n) {
    final theme = Theme.of(context);
    return [
      Text(l10n.knmiApiKeyExplanation),
      const SizedBox(height: 12),
      TextField(
        controller: _keyController,
        obscureText: _hidesKey,
        autocorrect: false,
        enableSuggestions: false,
        decoration: InputDecoration(
          labelText: l10n.knmiApiKeyTitle,
          hintText: l10n.knmiApiKeyHint,
          border: const OutlineInputBorder(),
          suffixIcon: IconButton(
            tooltip: _hidesKey ? l10n.showKey : l10n.hideKey,
            icon: Icon(_hidesKey ? Icons.visibility : Icons.visibility_off),
            onPressed: () => setState(() => _hidesKey = !_hidesKey),
          ),
        ),
      ),
      ListenableBuilder(
        listenable: _viewModel.updateKnmiApiKey,
        builder: (context, _) {
          final command = _viewModel.updateKnmiApiKey;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (command.error)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    command.errorObject is KnmiKeyRejected
                        ? l10n.knmiApiKeyRejected
                        : l10n.knmiApiKeySaveFailed,
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ),
              const SizedBox(height: 8),
              FilledButton(
                onPressed: command.running ? null : _saveKey,
                child: Text(l10n.save),
              ),
            ],
          );
        },
      ),
      const SizedBox(height: 12),
      Text(l10n.knmiApiKeyHowTo),
      TextButton.icon(
        onPressed: () => launchUrl(
          Uri.parse(_requestKeyUrl),
          mode: LaunchMode.externalApplication,
        ),
        icon: const Icon(Icons.open_in_new, size: 16),
        label: Text(l10n.knmiOpenApisPage),
      ),
    ];
  }
}

class _UnitsSetting extends StatelessWidget {
  const _UnitsSetting();

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<HomeViewModel>();
    return SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(context.l10n.imperialUnits),
      value: vm.units == WeatherUnits.imperial,
      onChanged: (on) =>
          vm.setUnits(on ? WeatherUnits.imperial : WeatherUnits.metric),
    );
  }
}

/// Adds the home screen widget, where the system lets an app ask for that.
class _WidgetSetting extends StatefulWidget {
  const _WidgetSetting();

  @override
  State<_WidgetSetting> createState() => _WidgetSettingState();
}

class _WidgetSettingState extends State<_WidgetSetting> {
  late final RainWidgetPlatform _widget = context.read<RainWidgetPlatform>();
  late final Future<bool> _canAdd = _widget.canAdd();

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _canAdd,
    builder: (context, canAdd) => canAdd.data != true
        ? const SizedBox.shrink()
        : ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(context.l10n.homeWidgetAdd),
            subtitle: Text(context.l10n.homeWidgetExplanation),
            trailing: const Icon(Icons.add_to_home_screen),
            onTap: _widget.add,
          ),
  );
}

class _RainAlertsSetting extends StatelessWidget {
  const _RainAlertsSetting();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final alerts = context.watch<RainAlertsController>();
    final status = alerts.status;
    if (status == RainAlertsStatus.unavailable) return const SizedBox.shrink();
    final isBlocked = status == RainAlertsStatus.blocked;
    String hour(int hour) =>
        ClockFormat.of(context).hour(DateTime.utc(2000, 1, 1, hour));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(l10n.rainAlertsChannelName),
          subtitle: Text(
            isBlocked ? l10n.rainAlertsBlocked : l10n.rainAlertsSetting,
          ),
          value: status == RainAlertsStatus.on,
          onChanged: (on) => on ? alerts.turnOn() : alerts.turnOff(),
        ),
        if (isBlocked)
          TextButton(
            onPressed: Geolocator.openAppSettings,
            child: Text(l10n.openSystemSettings),
          ),
        if (status == RainAlertsStatus.on) ...[
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
              l10n.rainAlertsQuiet(
                hour(RainCheckRunner.nightStart),
                hour(RainCheckRunner.nightEnd),
              ),
            ),
            value: alerts.isQuietAtNight,
            onChanged: alerts.setQuietAtNight,
          ),
          if (alerts.place?.name case final place?)
            Text(
              alerts.followsDevice
                  ? l10n.rainAlertsForDevice(place)
                  : l10n.rainAlertsFor(place),
            ),
          if (alerts.lastChecked case final checked?)
            Text(
              l10n.rainAlertsChecked(
                // On the user's own clock, whatever the place.
                ClockFormat.of(context).at(
                  checked,
                  utcOffset: DateTime.now().timeZoneOffset,
                  nowUtc: DateTime.now().toUtc(),
                ),
              ),
            ),
          if (alerts.otherPlace case final other?)
            TextButton(
              onPressed: alerts.moveHere,
              child: Text(
                l10n.rainAlertsMoveTo(other.name ?? l10n.currentLocation),
              ),
            ),
        ],
        const Divider(height: 32),
      ],
    );
  }
}
