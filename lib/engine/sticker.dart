import 'dart:math';
import 'dart:typed_data';

import 'ascii_renderer.dart';

/// One frame of an uploaded add-on and where it lands on the picture being
/// styled. The pixels stay on disk: whoever paints it reads frame [frame] of
/// [file], so nothing large travels between threads.
typedef Sticker = ({
  String file,
  int frame,
  int sourceWidth,
  int sourceHeight,
  double left,
  double top,
  double width,
  double height,
  double opacity,

  /// Black disappears and light adds, for glows filmed on black.
  bool glow,
});

/// Lays [pixels] onto [target] before the style is applied, so the add-on is
/// turned into characters or comic paint along with the footage.
void stick(RawFrame target, Uint8List pixels, Sticker s) {
  if (s.width <= 0 || s.height <= 0 || s.opacity <= 0) return;
  final out = target.rgba;
  final left = max(0, s.left.floor());
  final top = max(0, s.top.floor());
  final right = min(target.width, (s.left + s.width).ceil());
  final bottom = min(target.height, (s.top + s.height).ceil());

  // The source pixels under each target pixel.
  (int, int) span(int at, double start, double extent, int size) {
    final from = ((at - start) / extent * size).floor().clamp(0, size - 1);
    final to = ((at + 1 - start) / extent * size).ceil().clamp(from + 1, size);
    return (from, to);
  }

  final columns = [
    for (var x = left; x < right; x++)
      span(x, s.left, s.width, s.sourceWidth),
  ];
  final opacity = (s.opacity.clamp(0.0, 1.0) * 256).round();

  for (var y = top; y < bottom; y++) {
    final (y0, y1) = span(y, s.top, s.height, s.sourceHeight);
    // Big reductions sample every few pixels rather than all of them.
    final stepY = max(1, (y1 - y0) ~/ 4);
    for (var x = left; x < right; x++) {
      final (x0, x1) = columns[x - left];
      final stepX = max(1, (x1 - x0) ~/ 4);
      var r = 0, g = 0, b = 0, a = 0, count = 0;
      for (var sy = y0; sy < y1; sy += stepY) {
        var i = (sy * s.sourceWidth + x0) * 4;
        for (var sx = x0; sx < x1; sx += stepX, i += stepX * 4) {
          final alpha = pixels[i + 3];
          r += pixels[i] * alpha;
          g += pixels[i + 1] * alpha;
          b += pixels[i + 2] * alpha;
          a += alpha;
          count++;
        }
      }
      if (a == 0) continue;
      r ~/= a;
      g ~/= a;
      b ~/= a;
      var cover = a ~/ count;
      if (s.glow) {
        final most = max(r, max(g, b));
        if (most == 0) continue;
        cover = cover * most ~/ 255;
        r = r * 255 ~/ most;
        g = g * 255 ~/ most;
        b = b * 255 ~/ most;
      }
      cover = (cover * opacity) >> 8;
      if (cover == 0) continue;

      final i = (y * target.width + x) * 4;
      final under = out[i + 3] * (255 - cover) ~/ 255;
      final total = cover + under;
      out[i] = (r * cover + out[i] * under) ~/ total;
      out[i + 1] = (g * cover + out[i + 1] * under) ~/ total;
      out[i + 2] = (b * cover + out[i + 2] * under) ~/ total;
      out[i + 3] = total;
    }
  }
}
