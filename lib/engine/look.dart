import 'dart:typed_data';

import 'ascii_renderer.dart';
import 'depth.dart';

/// The choices of a style that repaints the finished picture (every style but
/// ASCII, which rebuilds it out of characters). Plain data, so it can be sent
/// to the export threads.
abstract interface class LookSettings {
  /// Text and drawings are painted along with the footage, not laid on top.
  bool get lettersInside;

  /// Painting needs to know how near things are.
  bool get usesDepth;

  /// How far a photo's nearest layers have slid at [tick], as a share of the
  /// frame's width.
  double swayAt(double beat);

  Painter painter(int width, int height);
}

/// Repaints pictures of one size. It keeps its tables between frames.
abstract interface class Painter {
  LookSettings get settings;
  int get width;
  int get height;

  /// Paints [picture]; [tick] is the frame number. [depth], when the style
  /// uses it, covers the same frame.
  RawFrame paint(RawFrame picture, int tick, [DepthMap? depth]);
}

/// A finished picture in the layout video encoders take (BT.709, limited).
Uint8List rgbaToNv12(RawFrame frame) {
  final width = frame.width, height = frame.height;
  final src = frame.rgba;
  final out = Uint8List(width * height * 3 ~/ 2);
  final chroma = width * height;
  for (var i = 0, p = 0; i < chroma; i++, p += 4) {
    out[i] = 16 + ((47 * src[p] + 157 * src[p + 1] + 16 * src[p + 2] + 128) >> 8);
  }
  for (var y = 0; y < height; y += 2) {
    var p = y * width * 4;
    var c = chroma + (y >> 1) * width;
    for (var x = 0; x < width; x += 2, p += 8, c += 2) {
      final q = p + width * 4;
      final r = (src[p] + src[p + 4] + src[q] + src[q + 4]) >> 2;
      final g = (src[p + 1] + src[p + 5] + src[q + 1] + src[q + 5]) >> 2;
      final b = (src[p + 2] + src[p + 6] + src[q + 2] + src[q + 6]) >> 2;
      out[c] = 128 + ((-26 * r - 86 * g + 112 * b + 128) >> 8);
      out[c + 1] = 128 + ((112 * r - 102 * g - 10 * b + 128) >> 8);
    }
  }
  return out;
}
