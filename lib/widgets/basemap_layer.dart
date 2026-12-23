import 'package:flutter/foundation.dart';
import 'package:flutter_map_maplibre/flutter_map_maplibre.dart';
import 'package:maplibre/maplibre.dart' show MapStyle;
import 'package:material_ui/material_ui.dart';

/// The map under the radar: OpenFreeMap's light Positron style.
///
/// OpenFreeMap is open source and needs no API key or registration. It serves
/// vector tiles, which MapLibre draws. Attribution is in `AttributionFooter`.
///
/// Positron has no dark version, so a dark theme inverts its greys. The web
/// draws the map in its own element, which only allows dimming.
class BasemapLayer extends StatelessWidget {
  const BasemapLayer({super.key});

  static const String styleUrl = 'https://tiles.openfreemap.org/styles/positron';

  /// Off in widget tests: MapLibre does not run there.
  @visibleForTesting
  static bool enabled = true;

  /// Inverts the greys. Positron's water is only a little bluer than its land,
  /// so the filter also enlarges that difference: without it the water would
  /// be lighter than the land and grey.
  static const _inverted = ColorFilter.matrix([
    3.18, 0, -4, 0, 220, //
    1.5, -0.82, -1.5, 0, 232, //
    -1.5, 0, 0.68, 0, 240, //
    0, 0, 0, 1, 0, //
  ]);

  @override
  Widget build(BuildContext context) {
    if (!enabled) return const SizedBox.shrink();
    final map = MapLibreLayer(
      style: const MapStyle.url(styleUrl),
      // Radar, weather and the marker keep working without the basemap.
      onError: (event) => debugPrint('Basemap error: $event'),
    );
    if (Theme.of(context).brightness == Brightness.light) return map;
    return kIsWeb
        ? Stack(
            children: [
              map,
              const Positioned.fill(
                child: IgnorePointer(
                  child: ColoredBox(color: Color(0x80000000)),
                ),
              ),
            ],
          )
        : ColorFiltered(colorFilter: _inverted, child: map);
  }
}
