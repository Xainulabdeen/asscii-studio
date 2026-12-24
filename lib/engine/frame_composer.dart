import 'dart:math';
import 'dart:typed_data';

import 'ascii_renderer.dart';
import 'ascii_settings.dart';
import 'depth.dart';
import 'look.dart';
import 'sticker.dart';

/// Where a clip's picture sits in the output frame, in output pixels, and how
/// bright it is.
typedef Placement = ({
  double left,
  double top,
  double width,
  double height,
  double opacity,
});

/// A mask drawn in one colour: a character, or a slice of rendered text.
class Sprite {
  const Sprite(this.width, this.height, this.mask);

  final int width;
  final int height;
  final Uint8List mask;
}

/// Sprites to stamp on one frame, packed for passing between threads:
/// sprite, x, y, colour, alpha (0..256) for each.
const overlayStride = 5;

/// One pixel per character cell, taken from wherever [at] puts [source].
/// Cells the picture does not cover come out transparent.
RawFrame sampleCells(
  RawFrame source,
  Placement at,
  int width,
  int height,
  int cellWidth,
  int cellHeight,
) {
  final grid = gridFor(width, height, cellWidth, cellHeight);
  final out = Uint8List(grid.columns * grid.rows * 4);
  final src = source.rgba;

  // For each column and row: the source pixels it reads, and how much of the
  // cell the picture covers.
  (Int32List, Int32List, Float64List) spans(
    int count,
    int cell,
    int limit,
    double start,
    double extent,
    int sourceSize,
  ) {
    final from = Int32List(count);
    final to = Int32List(count);
    final covered = Float64List(count);
    for (var i = 0; i < count; i++) {
      final a = (i * cell).toDouble();
      final b = min((i + 1) * cell, limit).toDouble();
      final lo = max(a, start);
      final hi = min(b, start + extent);
      if (hi <= lo) continue;
      covered[i] = (hi - lo) / (b - a);
      final s0 = ((lo - start) / extent * sourceSize).round();
      final s1 = ((hi - start) / extent * sourceSize).round();
      from[i] = s0.clamp(0, sourceSize - 1);
      to[i] = s1.clamp(from[i] + 1, sourceSize);
    }
    return (from, to, covered);
  }

  final (x0, x1, coverX) = spans(
    grid.columns,
    cellWidth,
    width,
    at.left,
    at.width,
    source.width,
  );
  final (y0, y1, coverY) = spans(
    grid.rows,
    cellHeight,
    height,
    at.top,
    at.height,
    source.height,
  );

  var o = 0;
  for (var row = 0; row < grid.rows; row++) {
    for (var column = 0; column < grid.columns; column++, o += 4) {
      final alpha = coverX[column] * coverY[row] * at.opacity;
      if (alpha <= 0) continue;
      var r = 0, g = 0, b = 0;
      for (var y = y0[row]; y < y1[row]; y++) {
        var i = (y * source.width + x0[column]) * 4;
        for (var x = x0[column]; x < x1[column]; x++, i += 4) {
          r += src[i];
          g += src[i + 1];
          b += src[i + 2];
        }
      }
      final count = (y1[row] - y0[row]) * (x1[column] - x0[column]);
      out[o] = r ~/ count;
      out[o + 1] = g ~/ count;
      out[o + 2] = b ~/ count;
      out[o + 3] = (alpha * 255).round();
    }
  }
  return RawFrame(out, grid.columns, grid.rows);
}

/// [source] shrunk to the given size by averaging, as the video decoder does.
RawFrame shrink(RawFrame source, int width, int height) {
  if (width >= source.width && height >= source.height) return source;
  final w = min(width, source.width);
  final h = min(height, source.height);
  final cells = sampleCells(
    source,
    (left: 0, top: 0, width: w.toDouble(), height: h.toDouble(), opacity: 1),
    w,
    h,
    1,
    1,
  );
  return cells;
}

/// The untouched picture in its place, for the "Original" view.
RawFrame placeOriginal(RawFrame source, Placement at, int width, int height) {
  final out = Uint8List(width * height * 4);
  Uint32List.view(out.buffer).fillRange(0, width * height, 0xFF000000);
  final left = max(0, at.left.round());
  final right = min(width, (at.left + at.width).round());
  final top = max(0, at.top.round());
  final bottom = min(height, (at.top + at.height).round());
  if (right <= left || bottom <= top) return RawFrame(out, width, height);

  final columns = Int32List(right - left);
  for (var x = left; x < right; x++) {
    columns[x - left] = ((x + 0.5 - at.left) / at.width * source.width)
        .floor()
        .clamp(0, source.width - 1);
  }
  final from = Uint32List.view(
    source.rgba.buffer,
    source.rgba.offsetInBytes,
    source.width * source.height,
  );
  final to = Uint32List.view(out.buffer);
  for (var y = top; y < bottom; y++) {
    final sy = ((y + 0.5 - at.top) / at.height * source.height).floor().clamp(
      0,
      source.height - 1,
    );
    for (var x = left; x < right; x++) {
      to[y * width + x] = from[sy * source.width + columns[x - left]];
    }
  }
  if (at.opacity < 1) {
    final keep = (at.opacity * 256).round();
    for (var i = 0; i < out.length; i += 4) {
      out[i] = out[i] * keep >> 8;
      out[i + 1] = out[i + 1] * keep >> 8;
      out[i + 2] = out[i + 2] * keep >> 8;
    }
  }
  return RawFrame(out, width, height);
}

/// Stamps the overlay onto an RGBA picture.
void drawOverlay(RawFrame frame, List<Sprite> sprites, Int32List overlay) {
  final out = frame.rgba;
  _forEachStamp(frame.width, frame.height, sprites, overlay, (
    sprite,
    x,
    y,
    colour,
    alpha,
    x0,
    y0,
    x1,
    y1,
  ) {
    final r = (colour >> 16) & 0xFF;
    final g = (colour >> 8) & 0xFF;
    final b = colour & 0xFF;
    for (var py = y0; py < y1; py++) {
      var m = (py - y) * sprite.width + x0 - x;
      var i = (py * frame.width + x0) * 4;
      for (var px = x0; px < x1; px++, m++, i += 4) {
        final a = (sprite.mask[m] * alpha) >> 8;
        if (a == 0) continue;
        out[i] += (r - out[i]) * a ~/ 255;
        out[i + 1] += (g - out[i + 1]) * a ~/ 255;
        out[i + 2] += (b - out[i + 2]) * a ~/ 255;
      }
    }
  });
}

/// Stamps the overlay onto an NV12 picture.
void drawOverlayNv12(
  Uint8List out,
  int width,
  int height,
  List<Sprite> sprites,
  Int32List overlay,
) {
  final chroma = width * height;
  _forEachStamp(width, height, sprites, overlay, (
    sprite,
    x,
    y,
    colour,
    alpha,
    x0,
    y0,
    x1,
    y1,
  ) {
    final (fy, fu, fv) = yuv(
      (colour >> 16) & 0xFF,
      (colour >> 8) & 0xFF,
      colour & 0xFF,
    );
    for (var py = y0; py < y1; py++) {
      var m = (py - y) * sprite.width + x0 - x;
      var i = py * width + x0;
      for (var px = x0; px < x1; px++, m++, i++) {
        final a = (sprite.mask[m] * alpha) >> 8;
        if (a != 0) out[i] += (fy - out[i]) * a ~/ 255;
      }
    }
    for (var cy = y0 & ~1; cy < y1; cy += 2) {
      final top = cy < y0 ? y0 : cy;
      final bottom = cy + 2 > y1 ? y1 : cy + 2;
      for (var cx = x0 & ~1; cx < x1; cx += 2) {
        final left = cx < x0 ? x0 : cx;
        final right = cx + 2 > x1 ? x1 : cx + 2;
        var sum = 0;
        for (var py = top; py < bottom; py++) {
          var m = (py - y) * sprite.width + left - x;
          for (var px = left; px < right; px++, m++) {
            sum += (sprite.mask[m] * alpha) >> 8;
          }
        }
        if (sum == 0) continue;
        final c = chroma + (cy >> 1) * width + cx;
        out[c] += (fu - out[c]) * sum ~/ 1020;
        out[c + 1] += (fv - out[c + 1]) * sum ~/ 1020;
      }
    }
  });
}

/// Calls [draw] with each sprite and the part of it that lands on the frame.
void _forEachStamp(
  int width,
  int height,
  List<Sprite> sprites,
  Int32List overlay,
  void Function(
    Sprite sprite,
    int x,
    int y,
    int colour,
    int alpha,
    int x0,
    int y0,
    int x1,
    int y1,
  )
  draw,
) {
  for (var i = 0; i < overlay.length; i += overlayStride) {
    final sprite = sprites[overlay[i]];
    final x = overlay[i + 1];
    final y = overlay[i + 2];
    final x0 = max(0, x);
    final y0 = max(0, y);
    final x1 = min(width, x + sprite.width);
    final y1 = min(height, y + sprite.height);
    if (x1 <= x0 || y1 <= y0) continue;
    draw(sprite, x, y, overlay[i + 3], overlay[i + 4], x0, y0, x1, y1);
  }
}

/// Reads the pixels of an uploaded add-on's frame.
typedef StickerReader = Uint8List Function(Sticker sticker);

/// The footage as character cells, with uploaded add-ons among them.
RawFrame asciiCells(
  RawFrame source,
  Placement at,
  int width,
  int height,
  GlyphAtlas atlas,
  List<Sticker> stickers,
  StickerReader read,
) {
  final cells = sampleCells(
    source,
    at,
    width,
    height,
    atlas.cellWidth,
    atlas.cellHeight,
  );
  for (final sticker in stickers) {
    stick(cells, read(sticker), sticker);
  }
  return cells;
}

/// A frame of a painted style: the footage in its place, uploaded add-ons on
/// it, the whole repainted, with lettering painted in or laid over as the
/// style asks.
RawFrame paintedFrame(
  RawFrame source,
  Placement at,
  Painter painter,
  List<Sticker> stickers,
  StickerReader read,
  double beat,
  List<Sprite> sprites,
  Int32List overlay, {
  DepthMap? depth,
}) {
  var picture = placeOriginal(source, at, painter.width, painter.height);
  final layers = painter.settings.usesDepth
      ? depth?.placed(at, painter.width, painter.height)
      : null;
  if (layers != null && layers.still) {
    // Only the footage moves; add-ons stay where they were put.
    picture = sway(
      picture,
      layers,
      painter.settings.swayAt(beat) * painter.width,
      left: max(0, at.left.round()),
      right: min(painter.width, (at.left + at.width).round()),
    );
  }
  for (final sticker in stickers) {
    final pixels = read(sticker);
    // Uploaded add-ons sit in front of everything in the footage.
    layers?.bring(sticker, pixels, painter.width, painter.height);
    stick(picture, pixels, sticker);
  }
  final inside = painter.settings.lettersInside;
  if (inside) drawOverlay(picture, sprites, overlay);
  // Cut-outs, glitches and flashes change on whole beats.
  final painted = painter.paint(picture, (beat + 1e-3).floor(), layers);
  if (!inside) drawOverlay(painted, sprites, overlay);
  return painted;
}

/// A whole ASCII preview frame: picture as characters, then the overlay.
RawFrame composeFrame(
  RawFrame source,
  Placement at,
  int width,
  int height,
  AsciiSettings settings,
  GlyphAtlas atlas,
  List<Sprite> sprites,
  Int32List overlay, {
  List<Sticker> stickers = const [],
  StickerReader? read,
}) {
  final frame = composeAscii(
    asciiCells(
      source,
      at,
      width,
      height,
      atlas,
      stickers,
      read ?? (_) => throw StateError('No reader for add-ons.'),
    ),
    width,
    height,
    settings,
    atlas,
  );
  drawOverlay(frame, sprites, overlay);
  return frame;
}
