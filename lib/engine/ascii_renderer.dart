import 'dart:typed_data';

import 'ascii_settings.dart';

/// One decoded picture: 8-bit RGBA, row by row.
class RawFrame {
  RawFrame(this.rgba, this.width, this.height, {this.from})
      : assert(rgba.length == width * height * 4);

  final Uint8List rgba;
  final int width;
  final int height;

  /// For a picture made to go between two of the footage's, the nearer one.
  final RawFrame? from;

  /// The footage's own picture behind this one: what there is to read depth of.
  RawFrame get basis => from ?? this;
}

/// Characters pre-drawn as coverage masks, so frames can be composed in pure Dart.
class GlyphAtlas {
  GlyphAtlas(this.cellWidth, this.cellHeight, this.masks)
      : assert(masks.isNotEmpty);

  final int cellWidth;
  final int cellHeight;

  /// One `cellWidth * cellHeight` alpha mask per character.
  final List<Uint8List> masks;

  /// The same masks ordered from least to most ink.
  late final List<Uint8List> byInk = () {
    final weighted = [
      for (final mask in masks) (mask, mask.fold<int>(0, (a, b) => a + b)),
    ]..sort((a, b) => a.$2.compareTo(b.$2));
    return [for (final entry in weighted) entry.$1];
  }();
}

/// Width in pixels of one character cell for a frame [frameWidth] wide.
int cellWidthFor(int frameWidth, int columns) {
  final width = (frameWidth / columns).round();
  return width < 3 ? 3 : width;
}

int cellHeightFor(int cellWidth) => (cellWidth * 1.7).round();

/// The cells needed to cover a frame. Edge cells may reach past it.
({int columns, int rows}) gridFor(
  int width,
  int height,
  int cellWidth,
  int cellHeight,
) => (
  columns: (width + cellWidth - 1) ~/ cellWidth,
  rows: (height + cellHeight - 1) ~/ cellHeight,
);

/// The average colour of every cell, as a picture with one pixel per cell.
/// In a cell picture, alpha says how strongly the cell's character shows.
RawFrame averageCells(RawFrame source, int cellWidth, int cellHeight) {
  final width = source.width;
  final height = source.height;
  final src = source.rgba;
  final grid = gridFor(width, height, cellWidth, cellHeight);
  final out = Uint8List(grid.columns * grid.rows * 4);

  var at = 0;
  for (var top = 0; top < height; top += cellHeight) {
    final bottom = top + cellHeight < height ? top + cellHeight : height;
    for (var left = 0; left < width; left += cellWidth, at += 4) {
      final right = left + cellWidth < width ? left + cellWidth : width;

      var r = 0, g = 0, b = 0;
      for (var y = top; y < bottom; y++) {
        var i = (y * width + left) * 4;
        for (var x = left; x < right; x++, i += 4) {
          r += src[i];
          g += src[i + 1];
          b += src[i + 2];
        }
      }
      final count = (bottom - top) * (right - left);
      out[at] = r ~/ count;
      out[at + 1] = g ~/ count;
      out[at + 2] = b ~/ count;
      out[at + 3] = 255;
    }
  }
  return RawFrame(out, grid.columns, grid.rows);
}

RawFrame renderAscii(
  RawFrame source,
  AsciiSettings settings,
  GlyphAtlas atlas,
) => composeAscii(
  averageCells(source, atlas.cellWidth, atlas.cellHeight),
  source.width,
  source.height,
  settings,
  atlas,
);

/// Draws the characters for [cells] into an RGBA picture.
RawFrame composeAscii(
  RawFrame cells,
  int width,
  int height,
  AsciiSettings settings,
  GlyphAtlas atlas,
) {
  final out = Uint8List(width * height * 4);
  final bgR = (settings.background >> 16) & 0xFF;
  final bgG = (settings.background >> 8) & 0xFF;
  final bgB = settings.background & 0xFF;

  // Whole pixels at once; every supported platform is little-endian.
  Uint32List.view(out.buffer).fillRange(
    0,
    width * height,
    0xFF000000 | (bgB << 16) | (bgG << 8) | bgR,
  );

  final cw = atlas.cellWidth;
  final ch = atlas.cellHeight;
  _forEachCell(cells, settings, atlas, (column, row, mask, strength, r, g, b) {
    final left = column * cw;
    final top = row * ch;
    final right = left + cw < width ? left + cw : width;
    final bottom = top + ch < height ? top + ch : height;

    for (var y = top; y < bottom; y++) {
      var m = (y - top) * cw;
      var i = (y * width + left) * 4;
      for (var x = left; x < right; x++, m++, i += 4) {
        final a = (mask[m] * strength) >> 8;
        if (a == 0) continue;
        out[i] = bgR + (r - bgR) * a ~/ 255;
        out[i + 1] = bgG + (g - bgG) * a ~/ 255;
        out[i + 2] = bgB + (b - bgB) * a ~/ 255;
      }
    }
  });

  return RawFrame(out, width, height);
}

/// Draws the characters straight into NV12 (BT.709, limited range), the layout
/// video encoders take. It is under half the size of RGBA.
Uint8List composeAsciiNv12(
  RawFrame cells,
  int width,
  int height,
  AsciiSettings settings,
  GlyphAtlas atlas,
) {
  final cw = atlas.cellWidth;
  final ch = atlas.cellHeight;
  assert(width.isEven && height.isEven);

  final chroma = width * height;
  final out = Uint8List(chroma + chroma ~/ 2);
  final bg = settings.background;
  final (bgY, bgU, bgV) = yuv((bg >> 16) & 0xFF, (bg >> 8) & 0xFF, bg & 0xFF);
  out.fillRange(0, chroma, bgY);
  Uint16List.view(out.buffer, chroma).fillRange(
    0,
    chroma ~/ 4,
    bgU | (bgV << 8),
  );

  _forEachCell(cells, settings, atlas, (column, row, mask, strength, r, g, b) {
    final left = column * cw;
    final top = row * ch;
    final right = left + cw < width ? left + cw : width;
    final bottom = top + ch < height ? top + ch : height;
    final (fgY, fgU, fgV) = yuv(r, g, b);

    for (var y = top; y < bottom; y++) {
      var m = (y - top) * cw;
      var i = y * width + left;
      for (var x = left; x < right; x++, m++, i++) {
        final a = (mask[m] * strength) >> 8;
        if (a != 0) out[i] = bgY + (fgY - bgY) * a ~/ 255;
      }
    }
    // One colour sample covers 2×2 pixels, which may straddle two cells, so
    // each cell adds its own share of the ink.
    for (var cy = top & ~1; cy < bottom; cy += 2) {
      final y0 = cy < top ? top : cy;
      final y1 = cy + 2 > bottom ? bottom : cy + 2;
      for (var cx = left & ~1; cx < right; cx += 2) {
        final x0 = cx < left ? left : cx;
        final x1 = cx + 2 > right ? right : cx + 2;
        var sum = 0;
        for (var y = y0; y < y1; y++) {
          var m = (y - top) * cw + x0 - left;
          for (var x = x0; x < x1; x++, m++) {
            sum += (mask[m] * strength) >> 8;
          }
        }
        if (sum == 0) continue;
        final c = chroma + (cy >> 1) * width + cx;
        out[c] += (fgU - bgU) * sum ~/ 1020;
        out[c + 1] += (fgV - bgV) * sum ~/ 1020;
      }
    }
  });

  return out;
}

/// BT.709, limited range.
(int, int, int) yuv(int r, int g, int b) => (
  16 + ((47 * r + 157 * g + 16 * b + 128) >> 8),
  128 + ((-26 * r - 86 * g + 112 * b + 128) >> 8),
  128 + ((112 * r - 102 * g - 10 * b + 128) >> 8),
);

/// Decides the character, its strength and its colour for every cell.
void _forEachCell(
  RawFrame cells,
  AsciiSettings settings,
  GlyphAtlas atlas,
  void Function(
    int column,
    int row,
    Uint8List mask,
    int strength,
    int r,
    int g,
    int b,
  )
  paint,
) {
  final bg = settings.background;
  // On a light background heavy characters must stand for dark areas.
  final light = _luma((bg >> 16) & 0xFF, (bg >> 8) & 0xFF, bg & 0xFF) > 0.5;
  final src = cells.rgba;
  final words = settings.textMode == TextMode.words;
  final glyphs = words ? atlas.masks : atlas.byInk;

  var cell = 0;
  for (var row = 0; row < cells.height; row++) {
    for (var column = 0; column < cells.width; column++, cell++) {
      var r = src[cell * 4];
      var g = src[cell * 4 + 1];
      var b = src[cell * 4 + 2];

      var level = ((_luma(r, g, b) - 0.5) * settings.contrast + 0.5)
          .clamp(0.0, 1.0);
      if (settings.invert != light) level = 1 - level;

      final Uint8List mask;
      var strength = 256;
      if (words) {
        mask = glyphs[cell % glyphs.length];
        strength = (level * 256).round();
      } else {
        mask = glyphs[(level * (glyphs.length - 1)).round()];
      }

      final alpha = src[cell * 4 + 3];
      if (alpha != 255) strength = strength * alpha ~/ 255;
      if (strength == 0) continue;

      switch (settings.colorMode) {
        case ColorMode.original:
          break;
        case ColorMode.tint:
          r = (settings.tint >> 16) & 0xFF;
          g = (settings.tint >> 8) & 0xFF;
          b = settings.tint & 0xFF;
        case ColorMode.mono:
          r = g = b = light ? 0 : 255;
      }

      paint(column, row, mask, strength, r, g, b);
    }
  }
}

double _luma(int r, int g, int b) =>
    (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255;
