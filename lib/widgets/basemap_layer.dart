import 'package:flutter/foundation.dart';
import 'package:flutter_map_maplibre/flutter_map_maplibre.dart';
import 'package:maplibre/maplibre.dart' show MapStyle;
import 'package:material_ui/material_ui.dart';

/// The map under the radar: OpenFreeMap's light Positron style.
///
/// OpenFreeMap is open source and needs no API key or registration. It serves
/// vector tiles, which MapLibre draws. Attribution is in `AttributionFooter`.
///
/// The map lies over the radar, or the rain would cover the place names. For
/// that a filter turns its light parts transparent and keeps the dark ones: the
/// text, borders and water. A dark theme makes those light instead, as Positron
/// has no dark version.
///
/// The web draws the map in its own element, which only allows dimming. There
/// it stays under the radar.
class BasemapLayer extends StatelessWidget {
  const BasemapLayer({super.key});

  static const String styleUrl = 'https://tiles.openfreemap.org/styles/positron';

  /// Off in widget tests: MapLibre does not run there.
  @visibleForTesting
  static bool enabled = true;

  /// Whether the last map has drawn all it had to load. The smoke test waits
  /// for this, and turns it off itself before it opens another map.
  @visibleForTesting
  static bool isIdle = false;

  /// Whether the rain shows through, so the map can lie over it.
  static const bool isTransparent = !kIsWeb;

  /// The colour of the land, under the map and the rain.
  static Color background(Brightness brightness) =>
      brightness == Brightness.dark
      ? const Color(0xFF1E2428)
      : const Color(0xFFFFFFFF);

  /// The darker, the less transparent. Text stays black, water becomes blue.
  static const _light = ColorFilter.matrix([
    0, 0, 0, 0, 0, //
    0, 0.35, 0, 0, 0, //
    0, 0, 0.7, 0, 0, //
    -0.3, -0.4, -0.3, 0, 255, //
  ]);

  /// The same, with light text and blue water.
  static const _dark = ColorFilter.matrix([
    -1, 0, 0, 0, 235, //
    0, -0.65, 0, 0, 235, //
    0, 0, -0.2, 0, 240, //
    -0.35, -0.45, -0.35, 0, 285, //
  ]);

  @override
  Widget build(BuildContext context) {
    if (!enabled) return const SizedBox.shrink();
    final map = MapLibreLayer(
      style: const MapStyle.url(styleUrl),
      onIdle: (_) => isIdle = true,
      // Radar, weather and the marker keep working without the basemap.
      onError: (event) => debugPrint('Basemap error: $event'),
    );
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (isTransparent) {
      return IgnorePointer(
        child: ColorFiltered(colorFilter: isDark ? _dark : _light, child: map),
      );
    }
    return isDark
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
        : map;
  }
}
