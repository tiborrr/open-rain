import 'package:clock/clock.dart';
import 'package:flutter/semantics.dart';
import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../controllers/rain_alerts_controller.dart';
import '../domain/models/dashboard_layout.dart';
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
              child: CustomScrollView(
                // Everything: a part that moves must not land where there is no
                // row yet, as it would lose the focus.
                scrollCacheExtent: const ScrollCacheExtent.pixels(5000),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                slivers: [
                  for (final (i, sliver) in [
                    // Who comes for the key must not have to look for it.
                    if (widget.showsKey)
                      SliverToBoxAdapter(child: _buildRadarSection(context)),
                    const SliverToBoxAdapter(child: _RainAlertsSection()),
                    const SliverToBoxAdapter(child: _PreferencesSection()),
                    const _DashboardSection(),
                    if (!widget.showsKey)
                      SliverToBoxAdapter(child: _buildRadarSection(context)),
                  ].indexed)
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(16, i == 0 ? 8 : 0, 16, 0),
                      sliver: sliver,
                    ),
                  SliverToBoxAdapter(
                    child: SizedBox(
                      height: MediaQuery.paddingOf(context).bottom,
                    ),
                  ),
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SettingsHeading(heading),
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
          _SettingsNote(note),
        const SizedBox(height: 24),
      ],
    );
  }
}

class _SettingsHeading extends StatelessWidget {
  const _SettingsHeading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 4, bottom: 8),
    child: SectionHeader(text),
  );
}

/// What else there is to say about a section, below its card.
class _SettingsNote extends StatelessWidget {
  const _SettingsNote(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
      child: Text(
        text,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// The parts of the dashboard: a switch to hide each, and a handle to move it.
/// The handle can be dragged, or opens a menu for who cannot drag.
///
/// Slivers, so that dragging to the edge scrolls the settings along.
class _DashboardSection extends StatefulWidget {
  const _DashboardSection();

  @override
  State<_DashboardSection> createState() => _DashboardSectionState();
}

class _DashboardSectionState extends State<_DashboardSection> {
  /// The list makes a new item for every new place. With a global key the row
  /// itself moves along, and keeps the keyboard focus.
  final _rowKeys = {
    for (final section in DashboardSection.values) section: GlobalKey(),
  };

  static String _nameOf(AppLocalizations l10n, DashboardSection section) =>
      switch (section) {
        DashboardSection.rainChart => l10n.sectionRainChart,
        DashboardSection.radarMap => l10n.sectionRadarMap,
        DashboardSection.hourly => l10n.sectionHourly,
        DashboardSection.daily => l10n.sectionDaily,
        DashboardSection.conditions => l10n.sectionConditions,
        DashboardSection.airQuality => l10n.sectionAirQuality,
        DashboardSection.sun => l10n.sectionSun,
      };

  /// By dragging, from the menu, or with the actions that the list itself gives
  /// to screen readers.
  void _move(int from, int to) {
    final vm = context.read<HomeViewModel>();
    final section = vm.dashboardLayout.order[from];
    vm.setDashboardLayout(vm.dashboardLayout.moved(from, to));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final row = _rowKeys[section]!.currentContext?.findRenderObject();
      if (row == null) return;
      row.showOnScreen(duration: const Duration(milliseconds: 200));
      // A screen reader loses the row when it moves. Back on it, it reads the
      // new place.
      row.sendSemanticsEvent(const FocusSemanticEvent());
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = Theme.of(context).colorScheme;
    final vm = context.watch<HomeViewModel>();
    final layout = vm.dashboardLayout;

    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: _SettingsHeading(l10n.settingsDashboardHeading),
        ),
        DecoratedSliver(
          decoration: AppTheme.card(context),
          sliver: SliverReorderableList(
            itemCount: layout.order.length,
            onReorderItem: _move,
            proxyDecorator: (child, _, _) => Material(
              color: colors.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(AppTheme.borderRadius),
              elevation: 4,
              child: child,
            ),
            itemBuilder: (context, index) {
              final section = layout.order[index];
              return Material(
                key: _rowKeys[section],
                type: MaterialType.transparency,
                child: Row(
                  children: [
                    ReorderableDragStartListener(
                      index: index,
                      child: _MoveHandle(
                        label: l10n.settingsDashboardPlace(
                          _nameOf(l10n, section),
                          index + 1,
                          layout.order.length,
                        ),
                        index: index,
                        last: layout.order.length - 1,
                        onMove: (to) => _move(index, to),
                      ),
                    ),
                    Expanded(
                      child: SwitchListTile(
                        contentPadding: const EdgeInsets.fromLTRB(4, 0, 16, 0),
                        title: Text(_nameOf(l10n, section)),
                        value: layout.shows(section),
                        onChanged: (visible) => vm.setDashboardLayout(
                          layout.withVisible(section, visible: visible),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
        SliverToBoxAdapter(child: _SettingsNote(l10n.settingsDashboardNote)),
        SliverToBoxAdapter(
          child: layout.isDefault
              ? const SizedBox(height: 24)
              : Padding(
                  padding: const EdgeInsets.only(top: 4, bottom: 12),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () =>
                          vm.setDashboardLayout(const DashboardLayout()),
                      icon: const Icon(Icons.restore, size: 18),
                      label: Text(l10n.settingsDashboardReset),
                    ),
                  ),
                ),
        ),
      ],
    );
  }
}

/// What to drag a part by, and a button for a menu that moves it.
class _MoveHandle extends StatefulWidget {
  const _MoveHandle({
    required this.label,
    required this.index,
    required this.last,
    required this.onMove,
  });

  /// For screen readers. It ends up on the same node as the move actions of the
  /// list, which has no name of its own.
  final String label;
  final int index;
  final int last;
  final ValueChanged<int> onMove;

  @override
  State<_MoveHandle> createState() => _MoveHandleState();
}

class _MoveHandleState extends State<_MoveHandle> {
  final _menu = MenuController();
  final _focusNode = FocusNode();
  final _firstItemFocusNode = FocusNode();
  bool _isOpen = false;

  @override
  void dispose() {
    _focusNode.dispose();
    _firstItemFocusNode.dispose();
    super.dispose();
  }

  void _toggle() {
    if (_isOpen) return _menu.close();
    _menu.open();
    // The menu does not take the focus itself: the arrow keys would go on in
    // the page.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _isOpen) _firstItemFocusNode.requestFocus();
    });
  }

  @override
  Widget build(BuildContext context) {
    // The words that the list uses for its actions for screen readers.
    final words = WidgetsLocalizations.of(context);
    final _MoveHandle(:index, :last) = widget;
    final firstEnabled = index > 0
        ? words.reorderItemToStart
        : words.reorderItemDown;
    // Back closes only the menu, not the settings.
    return PopScope(
      canPop: !_isOpen,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _menu.close();
      },
      // Not a PopupMenuButton: that is a route, and when it closes, TalkBack
      // goes to where the part was, or to the top of the settings.
      child: MenuAnchor(
        controller: _menu,
        childFocusNode: _focusNode,
        crossAxisUnconstrained: false,
        consumeOutsideTap: true,
        onOpen: () => setState(() => _isOpen = true),
        onClose: () => setState(() => _isOpen = false),
        menuChildren: [
          for (final (text, to, enabled) in [
            (words.reorderItemToStart, 0, index > 0),
            (words.reorderItemUp, index - 1, index > 0),
            (words.reorderItemDown, index + 1, index < last),
            (words.reorderItemToEnd, last, index < last),
          ])
            MenuItemButton(
              focusNode: text == firstEnabled ? _firstItemFocusNode : null,
              onPressed: enabled ? () => widget.onMove(to) : null,
              // Room between texts of two lines, when they are large.
              style: MenuItemButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
              ),
              child: Text(text),
            ),
        ],
        child: Semantics(
          button: true,
          expanded: _isOpen,
          label: widget.label,
          child: Padding(
            padding: const EdgeInsets.only(left: 4),
            child: Tooltip(
              message: context.l10n.settingsDashboardMove,
              // On a long press it would end the drag of who holds the handle
              // for a moment first.
              triggerMode: TooltipTriggerMode.manual,
              child: InkWell(
                focusNode: _focusNode,
                borderRadius: BorderRadius.circular(24),
                mouseCursor: SystemMouseCursors.grab,
                onTap: _toggle,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Icon(
                    Icons.drag_handle,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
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

    return _SettingsSection(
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
