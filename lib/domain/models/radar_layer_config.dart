import 'package:flutter_map/flutter_map.dart';

import '../../utils/knmi_api_client.dart';

/// Where the map gets the radar of one frame: map tiles ([urlTemplate]), or
/// one image of the whole radar area ([imageUri] at [imageBounds]).
class RadarLayerConfig {
  RadarLayerConfig.tiles(String this.urlTemplate, {this.headers})
    : imageUri = null,
      imageBounds = null,
      apiClient = null;

  RadarLayerConfig.image(
    Uri this.imageUri, {
    required LatLngBounds this.imageBounds,
    required KnmiApiClient this.apiClient,
    this.headers,
  }) : urlTemplate = null;

  final String? urlTemplate;
  final Uri? imageUri;
  final LatLngBounds? imageBounds;
  final Map<String, String>? headers;

  /// Loads the image (rate limit and pauses included).
  final KnmiApiClient? apiClient;
}
