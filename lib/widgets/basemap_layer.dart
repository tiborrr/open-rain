import 'package:flutter/widgets.dart';
import 'package:flutter_map_maplibre/flutter_map_maplibre.dart';
import 'package:maplibre/maplibre.dart' show MapStyle;

/// The map under the radar: OpenFreeMap's light Positron style.
///
/// OpenFreeMap is open source and needs no API key or registration. It serves
/// vector tiles, which MapLibre draws. Attribution is in `AttributionFooter`.
class BasemapLayer extends StatelessWidget {
  const BasemapLayer({super.key});

  static const String styleUrl = 'https://tiles.openfreemap.org/styles/positron';

  @override
  Widget build(BuildContext context) {
    return MapLibreLayer(
      style: const MapStyle.url(styleUrl),
      // Radar, weather and the marker keep working without the basemap.
      onError: (event) => debugPrint('Basemap error: $event'),
    );
  }
}
