import 'package:flutter_map/flutter_map.dart';
import 'package:http/http.dart' as http;

import '../../utils/knmi_api_client.dart';
import '../../utils/radar_palette.dart';

/// Where the map gets the radar of one frame: map tiles ([urlTemplate]), or
/// one image of the whole radar area ([imageUri] at [imageBounds]).
class RadarLayerConfig {
  RadarLayerConfig.tiles(
    String this.urlTemplate, {
    this.headers,
    this.maxNativeZoom,
    this.httpClient,
    this.legendPalette,
  }) : imageUri = null,
       imageBounds = null,
       apiClient = null;

  RadarLayerConfig.image(
    Uri this.imageUri, {
    required LatLngBounds this.imageBounds,
    required KnmiApiClient this.apiClient,
    this.headers,
    this.legendPalette,
  }) : urlTemplate = null,
       maxNativeZoom = null,
       httpClient = null;

  final String? urlTemplate;
  final Uri? imageUri;
  final LatLngBounds? imageBounds;
  final Map<String, String>? headers;

  /// Highest native zoom served by a tile provider before scaling up.
  final int? maxNativeZoom;

  /// Optional HTTP client for tile layers (e.g. shared client or test mock).
  final http.Client? httpClient;

  /// Legend palette matching the rendered radar imagery when it differs from
  /// the default theme-adaptive [RadarPalette].
  final RadarPalette? legendPalette;

  /// Loads the image (rate limit and pauses included).
  final KnmiApiClient? apiClient;
}
