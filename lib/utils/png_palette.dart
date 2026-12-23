import 'dart:typed_data';

/// The bytes of [png] with [recolor] applied to the colours of its palette.
///
/// Only an indexed PNG has one; KNMI's radar images are. Any other image comes
/// back as it was. This is much faster than changing a million pixels.
Uint8List recolorPng(
  Uint8List png,
  (int, int, int) Function(int r, int g, int b) recolor,
) {
  final data = ByteData.sublistView(png);
  // After the signature: chunks of length, type, content and checksum.
  for (var at = 8; at + 12 <= png.length;) {
    final length = data.getUint32(at);
    final content = at + 8;
    if (content + length + 4 > png.length) break;
    if (String.fromCharCodes(png, at + 4, content) == 'PLTE') {
      final result = Uint8List.fromList(png);
      for (var i = content; i + 2 < content + length; i += 3) {
        final (r, g, b) = recolor(png[i], png[i + 1], png[i + 2]);
        result.setAll(i, [r, g, b]);
      }
      ByteData.sublistView(result).setUint32(
        content + length,
        pngChecksum(Uint8List.sublistView(result, at + 4, content + length)),
      );
      return result;
    }
    at = content + length + 4;
  }
  return png;
}

/// The CRC-32 that ends each PNG chunk, over its type and content.
int pngChecksum(Uint8List bytes) {
  var crc = 0xFFFFFFFF;
  for (final byte in bytes) {
    crc ^= byte;
    for (var bit = 0; bit < 8; bit++) {
      crc = crc.isOdd ? (crc >>> 1) ^ 0xEDB88320 : crc >>> 1;
    }
  }
  return crc ^ 0xFFFFFFFF;
}
