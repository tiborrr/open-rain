import 'package:clock/clock.dart';
import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../controllers/rain_alerts_controller.dart';
import '../l10n/l10n.dart';
import '../services/rain_check_runner.dart';
import '../services/rain_widget_platform.dart';
import '../theme.dart';
import '../utils/clock_format.dart';
import '../utils/weather_units.dart';
import '../view_models/home_view_model.dart';
import 'section_header.dart';

/// Full-screen settings modal grouped into cards matching the dashboard.
class SettingsDialog extends StatefulWidget {
  const SettingsDialog({super.key, this.showsKey = false});

  /// Opens the KNMI API key section expanded, used from the radar quota banner.
  final bool showsKey;

  @override
  State<SettingsDialog> createState() => _SettingsDialogState();
}

bool _isLargeText(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(10) > 13;

class _SettingsDialogState extends State<SettingsDialog> {
  static const _requestKeyUrl = 'https://developer.dataplatform.knmi.nl/apis/';

  late final HomeViewModel _viewModel;
  late final TextEditingController _keyController;

  late bool _isKeyExpanded = widget.showsKey;
  bool _hidesKey = true;

  @override
  void initState() {
    super.initState();
    _viewModel = context.read<HomeViewModel>();
    _keyController = TextEditingController(text: _viewModel.knmiApiKey ?? '');
  }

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
    final theme = Theme.of(context);

    return ColoredBox(
      color: theme.colorScheme.surface,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: Scaffold(
            appBar: AppBar(
              backgroundColor: Colors.transparent,
              scrolledUnderElevation: 0,
              leading: IconButton(
                icon: const Icon(Icons.close),
                tooltip: l10n.close,
                onPressed: () => Navigator.of(context).pop(),
              ),
              title: Text(
                l10n.settings,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            body: SafeArea(
              top: false,
              bottom: false,
              child: ListView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: EdgeInsets.fromLTRB(
                  16,
                  8,
                  16,
                  24 + MediaQuery.paddingOf(context).bottom,
                ),
                children: [
                  const _RainAlertsSection(),
                  const _PreferencesSection(),
                  const SizedBox(height: 24),
                  _buildRadarSection(context),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildRadarSection(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isLargeText = _isLargeText(context);
    final hasKey = context.select<HomeViewModel, bool>(
      (vm) => vm.knmiApiKey != null,
    );
    final subtitleStyle = theme.textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
    );

    return _SettingsSection(
      heading: l10n.settingsRadarHeading,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              expanded: _isKeyExpanded,
              child: ListTile(
                leading: isLargeText
                    ? null
                    : Icon(Icons.key_outlined, color: colors.primary),
                title: Text(l10n.knmiApiKeyTitle),
                subtitle: Text(
                  hasKey ? l10n.knmiApiKeyActive : l10n.knmiApiKeyAnonymous,
                  style: subtitleStyle,
                ),
                trailing: AnimatedRotation(
                  turns: _isKeyExpanded ? 0.5 : 0,
                  duration: const Duration(milliseconds: 200),
                  child: Icon(
                    Icons.expand_more,
                    color: colors.onSurfaceVariant,
                  ),
                ),
                onTap: () => setState(() => _isKeyExpanded = !_isKeyExpanded),
              ),
            ),
            if (_isKeyExpanded) ...[
              const Divider(indent: 16, endIndent: 16),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(l10n.knmiApiKeyExplanation, style: subtitleStyle),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _keyController,
                      obscureText: _hidesKey,
                      autocorrect: false,
                      enableSuggestions: false,
                      decoration: InputDecoration(
                        labelText: l10n.knmiApiKeyTitle,
                        hintText: l10n.knmiApiKeyHint,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        suffixIcon: IconButton(
                          tooltip: _hidesKey ? l10n.showKey : l10n.hideKey,
                          icon: Icon(
                            _hidesKey ? Icons.visibility : Icons.visibility_off,
                          ),
                          onPressed: () =>
                              setState(() => _hidesKey = !_hidesKey),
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
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: colors.error,
                                  ),
                                ),
                              ),
                            const SizedBox(height: 12),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                FilledButton(
                                  onPressed: command.running ? null : _saveKey,
                                  child: Text(l10n.save),
                                ),
                                TextButton.icon(
                                  onPressed: () => launchUrl(
                                    Uri.parse(_requestKeyUrl),
                                    mode: LaunchMode.externalApplication,
                                  ),
                                  icon: const Icon(Icons.open_in_new, size: 16),
                                  label: Text(l10n.knmiOpenApisPage),
                                ),
                              ],
                            ),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 8),
                    Text(l10n.knmiApiKeyHowTo, style: subtitleStyle),
                  ],
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

/// A labeled card of settings rows, matching the dashboard's card sections.
class _SettingsSection extends StatelessWidget {
  const _SettingsSection({
    required this.heading,
    required this.children,
    this.footer,
  });

  final String heading;
  final List<Widget> children;
  final String? footer;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: SectionHeader(heading),
        ),
        Container(
          decoration: AppTheme.card(context),
          clipBehavior: Clip.antiAlias,
          child: Material(
            type: MaterialType.transparency,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < children.length; i++) ...[
                  if (i > 0) const Divider(indent: 16, endIndent: 16),
                  children[i],
                ],
              ],
            ),
          ),
        ),
        if (footer case final note?)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
            child: Text(
              note,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
      ],
    );
  }
}

class _RainAlertsSection extends StatelessWidget {
  const _RainAlertsSection();

  @override
  Widget build(BuildContext context) {
    final alerts = context.watch<RainAlertsController>();
    final status = alerts.status;
    if (status == RainAlertsStatus.unavailable) return const SizedBox.shrink();

    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isLargeText = _isLargeText(context);
    final subtitleStyle = theme.textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
    );
    final isBlocked = status == RainAlertsStatus.blocked;

    String hour(int hour) =>
        ClockFormat.of(context).hour(DateTime.utc(2000, 1, 1, hour));

    final place = alerts.place?.name;
    final checkedText = switch (alerts.lastChecked) {
      // On the user's own clock, whatever the place.
      final checked? => l10n.rainAlertsChecked(
        ClockFormat.of(context).at(
          checked,
          utcOffset: clock.now().timeZoneOffset,
          nowUtc: clock.now().toUtc(),
        ),
      ),
      null => null,
    };

    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: _SettingsSection(
        heading: l10n.settingsAlertsHeading,
      footer: isBlocked ? null : l10n.rainAlertsSetting,
      children: [
        SwitchListTile(
          secondary: isLargeText
              ? null
              : Icon(
                  isBlocked
                      ? Icons.notifications_off_outlined
                      : Icons.notifications_outlined,
                  color: isBlocked ? colors.error : colors.primary,
                ),
          title: Text(l10n.rainAlertsChannelName),
          subtitle: Text(
            isBlocked
                ? l10n.rainAlertsBlocked
                : l10n.rainAlertsChannelDescription,
            style: subtitleStyle,
          ),
          value: status == RainAlertsStatus.on,
          onChanged: (on) => on ? alerts.turnOn() : alerts.turnOff(),
        ),
        if (isBlocked)
          ListTile(
            leading: isLargeText
                ? null
                : Icon(Icons.open_in_new, color: colors.primary),
            title: Text(
              l10n.openSystemSettings,
              style: TextStyle(
                color: colors.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
            onTap: Geolocator.openAppSettings,
          ),
        if (status == RainAlertsStatus.on) ...[
          SwitchListTile(
            secondary: isLargeText
                ? null
                : Icon(Icons.bedtime_outlined, color: colors.primary),
            title: Text(l10n.rainAlertsQuietTitle),
            subtitle: Text(
              l10n.rainAlertsQuiet(
                hour(RainCheckRunner.nightStart),
                hour(RainCheckRunner.nightEnd),
              ),
              style: subtitleStyle,
            ),
            value: alerts.isQuietAtNight,
            onChanged: alerts.setQuietAtNight,
          ),
          if (place != null || checkedText != null)
            ListTile(
              leading: isLargeText
                  ? null
                  : Icon(
                      alerts.followsDevice
                          ? Icons.near_me_outlined
                          : Icons.location_on_outlined,
                      color: colors.primary,
                    ),
              title: Text(
                place != null ? l10n.rainAlertsFor(place) : checkedText!,
              ),
              subtitle:
                  place != null && (alerts.followsDevice || checkedText != null)
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (alerts.followsDevice)
                          Text(
                            l10n.rainAlertsFollowsDevice,
                            style: subtitleStyle,
                          ),
                        if (checkedText != null)
                          Text(checkedText, style: subtitleStyle),
                      ],
                    )
                  : null,
            ),
          if (alerts.otherPlace case final other?)
            ListTile(
              leading: isLargeText
                  ? null
                  : Icon(Icons.swap_horiz, color: colors.primary),
              title: Text(
                l10n.rainAlertsMoveTo(other.name ?? l10n.currentLocation),
                style: TextStyle(
                  color: colors.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              onTap: alerts.moveHere,
            ),
        ],
      ],
      ),
    );
  }
}

/// Units and, where supported by the platform, the home screen widget action.
class _PreferencesSection extends StatefulWidget {
  const _PreferencesSection();

  @override
  State<_PreferencesSection> createState() => _PreferencesSectionState();
}

class _PreferencesSectionState extends State<_PreferencesSection> {
  late final RainWidgetPlatform _widget = context.read<RainWidgetPlatform>();
  late final Future<bool> _canAdd = _widget.canAdd();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isLargeText = _isLargeText(context);
    final subtitleStyle = theme.textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
    );

    return FutureBuilder<bool>(
      future: _canAdd,
      builder: (context, canAdd) => _SettingsSection(
        heading: l10n.settingsPreferencesHeading,
        children: [
          const _UnitsTile(),
          if (canAdd.data == true)
            ListTile(
              leading: isLargeText
                  ? null
                  : Icon(Icons.widgets_outlined, color: colors.primary),
              title: Text(l10n.homeWidgetAdd),
              subtitle: Text(l10n.homeWidgetExplanation, style: subtitleStyle),
              trailing: isLargeText
                  ? null
                  : Icon(
                      Icons.add_to_home_screen,
                      color: colors.onSurfaceVariant,
                    ),
              onTap: _widget.add,
            ),
        ],
      ),
    );
  }
}

class _UnitsTile extends StatelessWidget {
  const _UnitsTile();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isLargeText = _isLargeText(context);
    final vm = context.watch<HomeViewModel>();

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (!isLargeText) ...[
                Icon(Icons.straighten_outlined, color: colors.primary),
                const SizedBox(width: 16),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(l10n.unitsTitle, style: theme.textTheme.bodyLarge),
                    Text(
                      vm.units == WeatherUnits.imperial
                          ? l10n.imperialUnits
                          : l10n.metricUnits,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<WeatherUnits>(
              showSelectedIcon: false,
              style: SegmentedButton.styleFrom(
                side: BorderSide(color: colors.outlineVariant),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              segments: [
                ButtonSegment(
                  value: WeatherUnits.metric,
                  label: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(l10n.unitsMetric),
                  ),
                ),
                ButtonSegment(
                  value: WeatherUnits.imperial,
                  label: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(l10n.unitsImperial),
                  ),
                ),
              ],
              selected: {vm.units},
              onSelectionChanged: (selected) => vm.setUnits(selected.first),
            ),
          ),
        ],
      ),
    );
  }
}
