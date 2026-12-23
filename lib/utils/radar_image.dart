import 'dart:async';
import 'dart:collection';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import 'knmi_api_client.dart';
import 'radar_palette.dart';

/// Which radar image is on the map.
enum RadarImageState {
  /// Still loading, and there is nothing to show yet.
  loading,
  current,

  /// From an earlier nowcast, because the newest one did not load.
  old,
  missing;

  bool get isVisible => this == current || this == old;
}

/// How loading an image went. [issuedAt] is the nowcast the image came from.
typedef RadarImageResult = ({RadarImageState state, DateTime? issuedAt});

/// The radar images that were loaded, one per time.
///
/// KNMI makes a new nowcast every 5 minutes, so an image of a time that was
/// still ahead gets outdated. Each image therefore keeps the nowcast it is
/// from.
final class RadarImageCache {
  RadarImageCache._();

  static final RadarImageCache instance = RadarImageCache._();

  static const int _maxEntries = 40;

  /// An older forecast than this is worse than no image.
  static const Duration maxAge = Duration(minutes: 30);

  final LinkedHashMap<Uri, ({Uint8List bytes, DateTime issuedAt})> _entries =
      LinkedHashMap();

  /// Counts the manual refreshes, which try missing images again at once.
  int refreshes = 0;

  /// The image at [uri], if it is recent enough to show for [issuedAt].
  ({Uint8List bytes, DateTime issuedAt})? get(Uri uri, DateTime issuedAt) {
    final entry = _entries[uri];
    if (entry == null || issuedAt.difference(entry.issuedAt) > maxAge) {
      return null;
    }
    return entry;
  }

  void put(Uri uri, DateTime issuedAt, Uint8List bytes) {
    _entries.remove(uri);
    _entries[uri] = (bytes: bytes, issuedAt: issuedAt);
    while (_entries.length > _maxEntries) {
      _entries.remove(_entries.keys.first);
    }
  }

  void clear() => _entries.clear();
}

/// The radar image of one time, loaded through [KnmiApiClient].
///
/// Never fails: without an image it is transparent, and [onResult] tells why
/// there is no rain to see.
@immutable
class RadarImage extends ImageProvider<RadarImage> {
  const RadarImage({
    required this.uri,
    required this.issuedAt,
    required this.apiClient,
    required this.palette,
    required this.onResult,
    this.headers,
    this.attempt = 0,
  });

  final Uri uri;

  /// The nowcast the image should be from.
  final DateTime issuedAt;
  final KnmiApiClient apiClient;
  final Map<String, String>? headers;

  /// Another number loads the image again after it was missing.
  final int attempt;
  /// The colours to show the rain in.
  final RadarPalette palette;
  final ValueChanged<RadarImageResult> onResult;

  @override
  Future<RadarImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(RadarImage key, ImageDecoderCallback decode) =>
      MultiFrameImageStreamCompleter(
        codec: _load(decode),
        scale: 1,
        debugLabel: '$uri',
      );

  Future<ui.Codec> _load(ImageDecoderCallback decode) async {
    final cache = RadarImageCache.instance;
    if (cache.get(uri, issuedAt)?.issuedAt != issuedAt) {
      final result = await apiClient.get(uri, headers: headers);
      if (result case KnmiSuccess(:final response)) {
        cache.put(uri, issuedAt, response.bodyBytes);
      }
    }
    if (cache.get(uri, issuedAt) case final image?) {
      try {
        final codec = await decode(
          await ui.ImmutableBuffer.fromUint8List(palette.apply(image.bytes)),
        );
        _report(
          image.issuedAt == issuedAt
              ? RadarImageState.current
              : RadarImageState.old,
          image.issuedAt,
        );
        return codec;
      } catch (e) {
        // KNMI also sends errors as text with status 200.
        debugPrint('RadarImage: not an image: $e');
        cache._entries.remove(uri);
      }
    }
    _report(RadarImageState.missing, null);
    return _transparent();
  }

  void _report(RadarImageState state, DateTime? issuedAt) {
    scheduleMicrotask(() {
      // From Flutter's own cache a new map would get the image without its
      // result, and keep waiting. [RadarImageCache] has it.
      PaintingBinding.instance.imageCache.evict(this);
      onResult((state: state, issuedAt: issuedAt));
    });
  }

  static Future<ui.Codec> _transparent() async => ui.ImageDescriptor.raw(
    await ui.ImmutableBuffer.fromUint8List(Uint8List(4)),
    width: 1,
    height: 1,
    pixelFormat: ui.PixelFormat.rgba8888,
  ).instantiateCodec();

  @override
  bool operator ==(Object other) =>
      other is RadarImage &&
      other.uri == uri &&
      other.issuedAt == issuedAt &&
      other.palette == palette &&
      other.attempt == attempt;

  @override
  int get hashCode => Object.hash(uri, issuedAt, palette, attempt);
}
