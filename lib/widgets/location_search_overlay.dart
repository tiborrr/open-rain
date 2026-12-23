import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../domain/models/location_models.dart';
import '../l10n/l10n.dart';
import '../utils/result.dart';
import '../view_models/home_view_model.dart';
import 'section_header.dart';

/// Search overlay reading the shared [HomeViewModel] from the surrounding
/// `Provider`.
///
/// Wraps `viewModel.searchCities` (a `Command1`) so progress and error state
/// come from the command itself instead of being re-implemented locally.
class LocationSearchOverlay extends StatefulWidget {
  const LocationSearchOverlay({super.key});

  /// Shorter names give no useful matches.
  static const int minQueryLength = 2;

  /// Wait for a pause in typing before searching.
  static const Duration debounce = Duration(milliseconds: 300);

  @override
  State<LocationSearchOverlay> createState() => _LocationSearchOverlayState();
}

class _LocationSearchOverlayState extends State<LocationSearchOverlay> {
  final TextEditingController _searchController = TextEditingController();
  late final HomeViewModel _viewModel = context.read<HomeViewModel>();
  Timer? _debounce;

  String get _query => _searchController.text.trim();

  @override
  void initState() {
    super.initState();
    // Without the results of the previous visit.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _viewModel.searchCities.cancel();
    });
  }

  void _onChanged(String _) {
    _debounce?.cancel();
    // Results of the previous text must not look like results of this one.
    _viewModel.searchCities.cancel();
    setState(() {});
    if (_query.length < LocationSearchOverlay.minQueryLength) return;
    _debounce = Timer(LocationSearchOverlay.debounce, _search);
  }

  void _search() {
    _debounce?.cancel();
    if (_query.length < LocationSearchOverlay.minQueryLength) return;
    _viewModel.searchCities.execute(_query);
  }

  void _select(LocationResult place) {
    _viewModel.selectPlace(place);
    Navigator.pop(context);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: TextField(
          controller: _searchController,
          autofocus: true,
          autocorrect: false,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: l10n.searchHint,
            border: InputBorder.none,
          ),
          onChanged: _onChanged,
          onSubmitted: (_) => _search(),
        ),
      ),
      body: SafeArea(
        top: false,
        child: ListenableBuilder(
          listenable: _viewModel.searchCities,
          builder: (context, _) => ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            children: [
              ListTile(
                leading: const Icon(Icons.my_location),
                title: Text(l10n.useCurrentLocation),
                onTap: () {
                  _viewModel.resetToGps();
                  Navigator.pop(context);
                },
              ),
              const Divider(),
              if (_query.length < LocationSearchOverlay.minQueryLength)
                ..._recentPlaces()
              else
                ..._results(),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _recentPlaces() {
    final places = _viewModel.recentPlaces;
    if (places.isEmpty) return const [];
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
        child: SectionHeader(context.l10n.recentPlaces),
      ),
      for (final place in places) _placeTile(place, Icons.history),
    ];
  }

  List<Widget> _results() {
    final l10n = context.l10n;
    final command = _viewModel.searchCities;
    return switch (command.result) {
      Ok(value: final places) when places.isEmpty => [
        _message(l10n.searchNoResults(_query)),
      ],
      Ok(value: final places) => [
        for (final place in places) _placeTile(place, Icons.location_city),
      ],
      Err() => [
        _message(l10n.searchFailed),
        Center(
          child: TextButton(onPressed: _search, child: Text(l10n.retry)),
        ),
      ],
      null => const [
        Padding(
          padding: EdgeInsets.all(24),
          child: Center(child: CircularProgressIndicator()),
        ),
      ],
    };
  }

  Widget _message(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(24, 24, 24, 8),
    child: Semantics(
      liveRegion: true,
      child: Text(text, textAlign: TextAlign.center),
    ),
  );

  Widget _placeTile(LocationResult place, IconData icon) {
    final region = place.region;
    return ListTile(
      leading: Icon(icon),
      title: Text(place.name),
      subtitle: region == null || region.isEmpty ? null : Text(region),
      onTap: () => _select(place),
    );
  }
}
