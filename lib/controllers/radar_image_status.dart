import '../utils/radar_image.dart';

/// Which radar images arrived, to tell "no rain" from "no image".
class RadarImageStatus {
  final Map<String, RadarImageResult> _results = {};
  final Map<String, int> _attempts = {};

  RadarImageState stateOf(String frameId) =>
      _results[frameId]?.state ?? RadarImageState.loading;

  /// The nowcast the image of [frameId] is from.
  DateTime? issuedAt(String frameId) => _results[frameId]?.issuedAt;

  /// False when images were tried and none arrived.
  bool get hasImages =>
      _results.isEmpty || _results.values.any((r) => r.state.isVisible);

  /// True when an image is worth trying again.
  bool get needsRetry =>
      _results.values.any((r) => r.state != RadarImageState.current);

  /// Counts up each time the image of [frameId] is tried again.
  int attempt(String frameId) => _attempts[frameId] ?? 0;

  void add(String frameId, RadarImageResult result) =>
      _results[frameId] = result;

  /// Tries every image that is missing or old again. They keep their old
  /// result until a new one is in, so the message on the map is steady.
  void retry() {
    for (final MapEntry(:key, :value) in _results.entries) {
      if (value.state != RadarImageState.current) {
        _attempts[key] = attempt(key) + 1;
      }
    }
  }

  /// Forgets frames that are no longer shown.
  void keepOnly(Set<String> frameIds) {
    _results.removeWhere((id, _) => !frameIds.contains(id));
    _attempts.removeWhere((id, _) => !frameIds.contains(id));
  }
}
