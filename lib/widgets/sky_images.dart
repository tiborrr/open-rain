import 'dart:ui' as ui;

import 'package:flutter/services.dart';

/// The clouds and the moon, made by `tool/sky_images.py`. The clouds have no
/// colour of their own: black is their shade and white is where light falls.
class SkyImages {
  const SkyImages._({
    required this.clouds,
    required this.decks,
    required this.scud,
    required this.fog,
    required this.moon,
  });

  final List<ui.Image> clouds;

  /// These and [fog] go on without an end: the right side fits the left one.
  /// Outside their [border], that repeats a little of the other side.
  ///
  /// From the back, which fills the sky, to the front. The others have gaps.
  final List<ui.Image> decks;

  /// Shreds that hang below the decks when it rains.
  final ui.Image scud;
  final ui.Image fog;

  /// The near side, full, with the north up.
  final ui.Image moon;

  static const border = 4.0;

  /// `null` until [load] is ready.
  static SkyImages? loaded;

  static Future<SkyImages>? _loading;

  /// Several widgets may ask at once: they get the same images. After a failure
  /// the next one tries again.
  static Future<SkyImages> load() =>
      _loading ??= _load().onError((Object error, StackTrace stack) {
        _loading = null;
        Error.throwWithStackTrace(error, stack);
      });

  static Future<SkyImages> _load() async {
    Future<ui.Image> image(String name) async {
      // Not ImmutableBuffer.fromAsset: that does not work on the web.
      final data = await rootBundle.load('assets/images/sky/$name.webp');
      final buffer = await ui.ImmutableBuffer.fromUint8List(
        Uint8List.sublistView(data),
      );
      final codec = await ui.instantiateImageCodecFromBuffer(buffer);
      return (await codec.getNextFrame()).image;
    }

    final images = await Future.wait([
      for (final name in const [
        'cumulus1',
        'cumulus2',
        'cumulus3',
        'deck1',
        'deck2',
        'deck3',
        'scud',
        'fog',
        'moon',
      ])
        image(name),
    ]);
    return loaded = SkyImages._(
      clouds: images.sublist(0, 3),
      decks: images.sublist(3, 6),
      scud: images[6],
      fog: images[7],
      moon: images[8],
    );
  }
}
