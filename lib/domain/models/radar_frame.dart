import 'package:flutter/foundation.dart';

@immutable
class RadarFrame {
  final String frameId;
  final DateTime time;

  /// The nowcast (UTC) the image of this frame should be from. A later one
  /// means that the image changed.
  final DateTime issuedAt;

  /// Whether this is what the radar saw, not what it expects.
  bool get isMeasured => !time.isAfter(issuedAt);

  const RadarFrame({
    required this.frameId,
    required this.time,
    DateTime? issuedAt,
  }) : issuedAt = issuedAt ?? time;

  Map<String, dynamic> toJson() => {
        'frameId': frameId,
        'time': time.toIso8601String(),
      };

  factory RadarFrame.fromJson(Map<String, dynamic> json) => RadarFrame(
        frameId: json['frameId'] as String,
        time: DateTime.parse(json['time'] as String),
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is RadarFrame &&
          runtimeType == other.runtimeType &&
          frameId == other.frameId &&
          time == other.time &&
          issuedAt == other.issuedAt;

  @override
  int get hashCode => Object.hash(frameId, time, issuedAt);
}
