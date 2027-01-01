import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_weather/l10n/l10n.dart';
import 'package:flutter_weather/view_models/home_view_model.dart';
import 'package:flutter_weather/widgets/basemap_layer.dart';
import 'package:flutter_weather/widgets/radar_map.dart';
import 'package:provider/provider.dart';

/// Whether the dashboard still waits for the map, the radar or the rain. For
/// the smoke test and the store screenshots.
bool isLoading() {
  final radar = find.byType(RadarMap).evaluate().firstOrNull;
  if (radar == null) return false; // the search page
  final home = radar.read<HomeViewModel>();
  return !BasemapLayer.isIdle ||
      home.loadDashboard.running ||
      home.isRadarLoading ||
      find.text(radar.l10n.loadingRadar).evaluate().isNotEmpty;
}
