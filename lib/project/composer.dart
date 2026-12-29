import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import '../engine/ascii_renderer.dart';
import '../engine/frame_composer.dart';
import '../engine/glyph_rasterizer.dart';
import 'addons.dart';
import 'project.dart';

/// Where [clip]'s picture goes [local] after it starts.
Placement placementFor(Clip clip, Duration local, int width, int height) {
  final across = width / clip.width;
  final down = height / clip.height;
  final scale =
      (clip.fit == FitMode.fit ? min(across, down) : max(across, down)) *
      clip.zoomAt(local);
  final w = clip.width * scale;
  final h = clip.height * scale;
  return (
    left: (width - w) / 2,
    top: (height - h) / 2,
    width: w,
    height: h,
    opacity: clip.opacityAt(local),
  );
}

/// The most a text block or add-on can take of the frame's width.
const _widest = 0.94;

/// One sprite of a layer, placed relative to the layer's centre.
class _Piece {
  const _Piece(this.sprite, this.dx, this.dy, this.colour,
      [this.alpha = 1, this.letter = -1, this.face = true]);

  final int sprite;
  final double dx;
  final double dy;
  final int colour;
  final double alpha;

  /// Which letter it belongs to, for letter-by-letter motion; -1 for backing.
  final int letter;

  /// Part of the lettering itself, which the comic style gives colour edges.
  final bool face;
}

class _Block {
  const _Block(this.pieces, this.letters, this.height, this.cursor);

  final List<_Piece> pieces;
  final int letters;
  final double height;

  /// The sprite that follows the last typed letter.
  final int? cursor;
}

class _Glyphs {
  const _Glyphs(this.base, this.index, this.cellWidth, this.cellHeight,
      this.blank, this.halo);

  final int base;
  final Map<String, int> index;
  final int cellWidth;
  final int cellHeight;

  /// A solid cell, used to clear the picture behind a character.
  final int blank;

  /// A wider patch with soft edges, to set an add-on apart from the picture.
  final int halo;
}

/// Turns layers into sprite stamps. Call [prepare] before [frame]; anything
/// slow (drawing characters) happens there and is kept.
class OverlayComposer {
  List<Sprite> sprites = [];
  final _glyphs = <String, _Glyphs>{};
  final _text = <String, _Block>{};

  String _textKey(TextLayer l, int width, int height) =>
      '${l.look.name}|${l.size}|${l.colour}|${width}x$height|${l.text}';

  int _cellWidthOf(AddonLayer layer, int width, int height) {
    final grid = addonGrid(layer.kind);
    final byHeight = layer.size * height / grid.rows / 1.7;
    final byWidth = width * _widest / grid.columns;
    return max(2, min(byHeight, byWidth).round());
  }

  Future<_Glyphs> _atlas(String characters, int cellWidth) async {
    final key = '$cellWidth|$characters';
    final cached = _glyphs[key];
    if (cached != null) return cached;
    final atlas = await buildGlyphAtlas(characters, cellWidth);
    final base = sprites.length;
    for (final mask in atlas.masks) {
      sprites.add(Sprite(atlas.cellWidth, atlas.cellHeight, mask));
    }
    final blank = sprites.length;
    sprites.add(
      Sprite(
        atlas.cellWidth,
        atlas.cellHeight,
        Uint8List(atlas.cellWidth * atlas.cellHeight)
          ..fillRange(0, atlas.cellWidth * atlas.cellHeight, 255),
      ),
    );
    final halo = sprites.length;
    sprites.add(_patch(atlas.cellWidth * 3, atlas.cellHeight * 2));
    var i = 0;
    return _glyphs[key] = _Glyphs(
      base,
      {for (final rune in characters.runes) String.fromCharCode(rune): i++},
      atlas.cellWidth,
      cellHeightFor(cellWidth),
      blank,
      halo,
    );
  }

  Future<void> prepare(List<Layer> layers, int width, int height) async {
    // Editing text leaves old slices behind, so start over now and then.
    if (sprites.length > 6000) {
      sprites = [];
      _glyphs.clear();
      _text.clear();
    }
    for (final layer in layers) {
      switch (layer) {
        case AddonLayer():
          await _atlas(addonCharset, _cellWidthOf(layer, width, height));
        case TextLayer():
          final key = _textKey(layer, width, height);
          _text[key] ??= await _buildText(layer, width, height);
        case MediaLayer():
          break;
      }
    }
  }

  /// The stamps for everything showing at [time]. In the comic style lettering
  /// gets an ink shadow and colour edges printed apart, in the console style a
  /// hard black shadow, and in the neon style a halo in its two [lights].
  /// Uploaded add-ons are not stamps: they are painted into the picture itself.
  Int32List frame(
    List<Layer> layers,
    Duration time,
    int width,
    int height,
    int background, {
    VideoStyle style = VideoStyle.ascii,
    (int, int) lights = (0xFF1FF4FF, 0xFFFF1FCF),
  }) {
    final painted = style != VideoStyle.ascii;
    final out = <int>[];
    // Which stamps of the current layer are its lettering.
    final faces = <int>[];
    void stamp(
      int sprite,
      double x,
      double y,
      int colour,
      double alpha, [
      bool face = true,
    ]) {
      if (alpha <= 0.01) return;
      if (face) faces.add(out.length);
      out
        ..add(sprite)
        ..add(x.round())
        ..add(y.round())
        ..add(colour)
        ..add((alpha.clamp(0.0, 1.0) * 256).round());
    }

    for (final layer in layers) {
      if (!layer.isShownAt(time)) continue;
      faces.clear();
      final t = (time - layer.at).inMicroseconds / 1e6;
      final length = layer.length.inMicroseconds / 1e6;
      final cx = layer.x * width;
      final cy = layer.y * height;
      final leaving = ((length - t) / 0.3).clamp(0.0, 1.0);
      switch (layer) {
        case AddonLayer():
          final cell = _cellWidthOf(layer, width, height);
          final glyphs = _glyphs['$cell|$addonCharset'];
          if (glyphs == null) continue;
          final grid = addonGrid(layer.kind);
          final left = cx - grid.columns * glyphs.cellWidth / 2;
          final top = cy - grid.rows * glyphs.cellHeight / 2;
          final marks = addonMarks(layer.kind, t, length, layer.colour);
          // Dim the picture around each character so it reads clearly. Painted
          // styles shadow their lettering, and soft patches look dirty there.
          for (final mark in painted ? const <Never>[] : marks) {
            stamp(
              glyphs.halo,
              left + (mark.column - 1) * glyphs.cellWidth,
              top + (mark.row - 0.5) * glyphs.cellHeight,
              background,
              mark.alpha * leaving * 0.7,
              false,
            );
          }
          for (final mark in marks) {
            final index = glyphs.index[mark.char];
            if (index == null) continue;
            stamp(
              glyphs.base + index,
              left + mark.column * glyphs.cellWidth,
              top + mark.row * glyphs.cellHeight,
              mark.colour,
              mark.alpha * leaving,
            );
          }
        case TextLayer():
          final block = _text[_textKey(layer, width, height)];
          if (block != null) {
            _textFrame(block, layer, t, length, cx, cy, stamp);
          }
        case MediaLayer():
          break;
      }
      if (faces.isNotEmpty) {
        final d = max(2, (height * 0.006).round());
        switch (style) {
          case VideoStyle.comic:
            _underlay(out, faces, [
              (d * 2, d * 2, 0xFF12061F, 256),
              (-d, -(d ~/ 2), 0xFF00E1FF, 256),
              (d, d ~/ 2, 0xFFFF2BC2, 256),
            ]);
          case VideoStyle.retro:
            _underlay(out, faces, [
              (d, d, 0xFF000000, 256),
              (d * 2, d * 2, 0xFF000000, 256),
            ]);
          case VideoStyle.cyberpunk:
            final (left, right) = lights;
            // A wide faint halo, then a bright rim hugging the letters, on a
            // dark drop so they read over any colour.
            _underlay(out, faces, [
              for (final (x, y) in const [(-3, 0), (0, -3), (0, 3), (-2, -2)])
                (x * d, y * d, left, 56),
              for (final (x, y) in const [(3, 0), (2, 2), (2, -2), (-2, 2)])
                (x * d, y * d, right, 56),
              (d * 2, d * 2, 0xFF0A0424, 230),
              (-d, 0, left, 256),
              (0, -d, left, 256),
              (d, 0, right, 256),
              (0, d, right, 256),
            ]);
          default:
            break;
        }
      }
    }
    return Int32List.fromList(out);
  }

  /// Slips coloured copies of the lettering in underneath it.
  /// Each copy is (right, down, colour, strength out of 256).
  void _underlay(
    List<int> out,
    List<int> faces,
    List<(int, int, int, int)> copies,
  ) {
    final under = <int>[
      for (final (dx, dy, colour, strength) in copies)
        for (final i in faces) ...[
          out[i],
          out[i + 1] + dx,
          out[i + 2] + dy,
          colour,
          (out[i + 4] * strength) >> 8,
        ],
    ];
    out.insertAll(faces.first, under);
  }

  void _textFrame(
    _Block block,
    TextLayer layer,
    double t,
    double length,
    double cx,
    double cy,
    void Function(int, double, double, int, double, [bool]) stamp,
  ) {
    final motion = layer.motion;
    final leaving = motion == TextMotion.none
        ? 1.0
        : ((length - t) / 0.3).clamp(0.0, 1.0);
    // Typing finishes within the first half of the layer's life.
    final rate = max(14.0, block.letters / max(0.2, length * 0.5));
    final typed = motion == TextMotion.type ? (t * rate).floor() : block.letters;
    var cursorX = 0.0, cursorY = 0.0, sawCursor = false;

    for (final piece in block.pieces) {
      var dy = 0.0;
      var alpha = piece.alpha * leaving;
      final letter = piece.letter;
      switch (motion) {
        case TextMotion.none:
          break;
        case TextMotion.fade:
          alpha *= (t / 0.5).clamp(0.0, 1.0);
        case TextMotion.type:
          if (letter >= typed) continue;
          if (letter >= 0 && letter == typed - 1) {
            cursorX = max(cursorX, piece.dx + sprites[piece.sprite].width);
            cursorY = piece.dy;
            sawCursor = true;
          }
        case TextMotion.spring:
          final since = t - max(0, letter) * 0.035;
          dy = (1 - spring(since * 1.2)) * -block.height * 0.9;
          alpha *= (since * 6).clamp(0.0, 1.0);
        case TextMotion.wave:
          if (letter >= 0) dy = sin(t * 5 - letter * 0.55) * block.height * 0.1;
          alpha *= (t / 0.3).clamp(0.0, 1.0);
      }
      stamp(piece.sprite, cx + piece.dx, cy + piece.dy + dy, piece.colour,
          alpha, piece.face);
    }

    final cursor = block.cursor;
    final blink = (t * 2.5).floor().isEven;
    if (cursor != null && sawCursor && motion == TextMotion.type && blink) {
      stamp(cursor, cx + cursorX, cy + cursorY, layer.colour, leaving);
    }
  }

  Future<_Block> _buildText(TextLayer layer, int width, int height) async {
    final lines = layer.text.split('\n').take(4).toList();
    return switch (layer.look) {
      TextLook.plain ||
      TextLook.outline ||
      TextLook.tag => _solidText(layer, lines, width, height),
      TextLook.banner ||
      TextLook.dots => _bannerText(layer, lines, width, height),
      TextLook.boxed ||
      TextLook.terminal => _cellText(layer, lines, width, height),
    };
  }

  /// Ordinary lettering, cut into one sprite per letter.
  Future<_Block> _solidText(
    TextLayer layer,
    List<String> lines,
    int width,
    int height,
  ) async {
    var size = max(8.0, layer.size * height);
    final longest = [
      for (final line in lines) await _measure(line, size),
    ].fold(0.0, max);
    if (longest > width * _widest) size *= width * _widest / longest;

    final rasters = [for (final line in lines) await _raster(line, size)];
    final lineHeight = rasters.first.height.toDouble();
    final total = lineHeight * rasters.length;
    final dark = _luminance(layer.colour) < 0.45;
    final behind = dark ? 0xFFFFFFFF : 0xFF000000;
    final edge = max(1, (size * 0.045).round());

    final under = <_Piece>[];
    final pieces = <_Piece>[];
    var letter = 0;
    for (var row = 0; row < rasters.length; row++) {
      final raster = rasters[row];
      final left = -raster.width / 2;
      final top = -total / 2 + row * lineHeight;

      if (layer.look == TextLook.tag && raster.width > 0) {
        final pad = (size * 0.3).round();
        final box = _add(_filled(raster.width + pad * 2, raster.height));
        under.add(_Piece(box, left - pad, top, layer.colour));
      }

      for (var i = 0; i < raster.cuts.length - 1; i++) {
        final from = raster.cuts[i];
        final to = raster.cuts[i + 1];
        if (to <= from) continue;
        final slice = _slice(raster, from, to);
        final x = left + from;
        switch (layer.look) {
          case TextLook.tag:
            final id = _add(slice);
            pieces.add(_Piece(id, x, top, behind, 1, letter, false));
          case TextLook.outline:
            final ring = _ring(slice, edge);
            final id = _add(ring);
            // A dark shadow under a bright outline keeps it readable.
            final halo = _add(_grow(ring, edge));
            under.add(
              _Piece(
                halo,
                x - edge * 2,
                top - edge * 2,
                behind,
                0.7,
                letter,
                false,
              ),
            );
            pieces.add(
              _Piece(id, x - edge, top - edge, layer.colour, 1, letter),
            );
          default:
            final id = _add(slice);
            final glow = _add(_grow(slice, edge));
            under.add(
              _Piece(glow, x - edge, top - edge, behind, 0.75, letter, false),
            );
            pieces.add(_Piece(id, x, top, layer.colour, 1, letter));
        }
        letter++;
      }
    }
    final cursor = _add(
      _filled(max(2, (size * 0.4).round()), max(1, lineHeight.round())),
    );
    return _Block([...under, ...pieces], letter, total, cursor);
  }

  /// Big letters built out of characters.
  Future<_Block> _bannerText(
    TextLayer layer,
    List<String> lines,
    int width,
    int height,
  ) async {
    const rows = 9; // Character rows per line of text.
    final dots = layer.look == TextLook.dots;
    final rasters = [
      for (final line in lines) await _raster(line, rows * 1.0, spacing: 1),
    ];
    final columns = rasters.fold(1, (most, r) => max(most, r.width * 2));

    // Two columns for each sampled pixel keeps letters from looking squeezed.
    final lineRows = rasters.first.height;
    final byHeight = layer.size * height / rows / 1.7;
    final byWidth = width * _widest / columns;
    final cell = max(2, min(byHeight * 1.2, byWidth).floor());
    final glyphs = await _atlas('#@:o+.', cell);

    final total = lineRows * glyphs.cellHeight * lines.length * 1.0;
    final backing = <_Piece>[];
    final pieces = <_Piece>[];
    var letter = 0;
    for (var row = 0; row < rasters.length; row++) {
      final raster = rasters[row];
      final left = -raster.width * 2 * glyphs.cellWidth / 2;
      final top = -total / 2 + row * lineRows * glyphs.cellHeight;
      for (var i = 0; i < raster.cuts.length - 1; i++) {
        var used = false;
        for (var x = raster.cuts[i]; x < raster.cuts[i + 1]; x++) {
          for (var y = 0; y < raster.height; y++) {
            final ink = raster.mask[y * raster.width + x];
            if (ink < 70) continue;
            used = true;
            final char = dots
                ? (ink > 150 ? 'o' : '.')
                : (ink > 170 ? '#' : ':');
            for (var half = 0; half < 2; half++) {
              final dx = left + (x * 2 + half) * glyphs.cellWidth;
              final dy = top + y * glyphs.cellHeight;
              backing.add(
                _Piece(glyphs.blank, dx, dy, 0xFF000000, 0.75, letter, false),
              );
              pieces.add(
                _Piece(glyphs.base + glyphs.index[char]!, dx, dy, layer.colour,
                    1, letter),
              );
            }
          }
        }
        if (used) letter++;
      }
    }
    return _Block([...backing, ...pieces], letter, total, null);
  }

  /// Typed characters on a grid, in a drawn box or a terminal window.
  Future<_Block> _cellText(
    TextLayer layer,
    List<String> lines,
    int width,
    int height,
  ) async {
    final terminal = layer.look == TextLook.terminal;
    final text = [
      for (var i = 0; i < lines.length; i++)
        terminal ? '${i == 0 ? '> ' : '  '}${lines[i]}' : lines[i],
    ];
    final inner = text.fold(1, (most, l) => max(most, l.runes.length));
    final columns = inner + 4;
    final rows = text.length + 2;

    final characters = {
      for (final line in text)
        for (final rune in line.runes) String.fromCharCode(rune),
      '+', '-', '|', '_', 'o', ' ',
    }.join();
    final byHeight = layer.size * height / 1.7;
    final byWidth = width * _widest / columns;
    final cell = max(3, min(byHeight * 0.8, byWidth).floor());
    final glyphs = await _atlas(characters, cell);

    final left = -columns * glyphs.cellWidth / 2;
    final top = -rows * glyphs.cellHeight / 2;
    final pieces = <_Piece>[];
    void put(int column, int row, String char, [int letter = -1]) {
      final index = glyphs.index[char];
      if (index == null || char == ' ') return;
      pieces.add(
        _Piece(
          glyphs.base + index,
          left + column * glyphs.cellWidth,
          top + row * glyphs.cellHeight,
          layer.colour,
          1,
          letter,
        ),
      );
    }

    for (var row = 0; row < rows; row++) {
      for (var column = 0; column < columns; column++) {
        pieces.add(
          _Piece(
            glyphs.blank,
            left + column * glyphs.cellWidth,
            top + row * glyphs.cellHeight,
            0xFF000000,
            0.85,
            -1,
            false,
          ),
        );
      }
    }
    for (var column = 0; column < columns; column++) {
      final corner = column == 0 || column == columns - 1;
      final button = terminal && (column == 2 || column == 4 || column == 6);
      put(column, 0, corner ? '+' : (button ? 'o' : '-'));
      put(column, rows - 1, corner ? '+' : '-');
    }
    for (var row = 1; row < rows - 1; row++) {
      put(0, row, '|');
      put(columns - 1, row, '|');
    }
    var letter = 0;
    for (var row = 0; row < text.length; row++) {
      final runes = text[row].runes.toList();
      final indent = terminal ? 2 : 2 + (inner - runes.length) ~/ 2;
      for (var i = 0; i < runes.length; i++) {
        put(indent + i, row + 1, String.fromCharCode(runes[i]), letter++);
      }
    }
    return _Block(
      pieces,
      letter,
      rows * glyphs.cellHeight * 1.0,
      glyphs.base + glyphs.index['_']!,
    );
  }

  int _add(Sprite sprite) {
    sprites.add(sprite);
    return sprites.length - 1;
  }
}

/// A round patch, solid in the middle and fading to nothing at its edge.
Sprite _patch(int width, int height) {
  final mask = Uint8List(width * height);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final dx = (x + 0.5) / width * 2 - 1;
      final dy = (y + 0.5) / height * 2 - 1;
      final edge = 1 - sqrt(dx * dx + dy * dy);
      mask[y * width + x] = (edge * 2.2).clamp(0.0, 1.0) * 255 ~/ 1;
    }
  }
  return Sprite(width, height, mask);
}

Sprite _filled(int width, int height) => Sprite(
  width,
  height,
  Uint8List(width * height)..fillRange(0, width * height, 255),
);

double _luminance(int colour) =>
    (0.2126 * ((colour >> 16) & 0xFF) +
        0.7152 * ((colour >> 8) & 0xFF) +
        0.0722 * (colour & 0xFF)) /
    255;

/// One line of lettering as a mask, with the column where each letter starts.
typedef _Raster = ({Uint8List mask, int width, int height, List<int> cuts});

TextPainter _painter(String line, double size, [double spacing = 0]) =>
    TextPainter(
  text: TextSpan(
    text: line.isEmpty ? ' ' : line,
    style: TextStyle(
      color: const Color(0xFFFFFFFF),
      fontFamily: 'Bahnschrift',
      fontFamilyFallback: const ['Segoe UI', 'Arial'],
      fontWeight: FontWeight.w700,
      fontSize: size,
      height: 1.15,
      letterSpacing: spacing,
    ),
  ),
  textDirection: TextDirection.ltr,
)..layout();

Future<double> _measure(String line, double size) async {
  final painter = _painter(line, size);
  final width = painter.width;
  painter.dispose();
  return width;
}

Future<_Raster> _raster(String line, double size, {double spacing = 0}) async {
  final painter = _painter(line, size, spacing);
  final width = max(1, painter.width.ceil());
  final height = max(1, painter.height.ceil());

  final cuts = <int>[0];
  var offset = 0;
  for (final rune in line.runes) {
    offset += rune > 0xFFFF ? 2 : 1;
    final x = painter
        .getOffsetForCaret(TextPosition(offset: offset), Rect.zero)
        .dx
        .round()
        .clamp(cuts.last, width);
    cuts.add(x);
  }
  cuts.last = width;

  final recorder = ui.PictureRecorder();
  painter.paint(Canvas(recorder), Offset.zero);
  final picture = recorder.endRecording();
  final image = await picture.toImage(width, height);
  final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  final mask = Uint8List(width * height);
  for (var i = 0; i < mask.length; i++) {
    mask[i] = data!.getUint8(i * 4 + 3);
  }
  picture.dispose();
  image.dispose();
  painter.dispose();
  return (mask: mask, width: width, height: height, cuts: cuts);
}

Sprite _slice(_Raster raster, int from, int to) {
  final width = to - from;
  final mask = Uint8List(width * raster.height);
  for (var y = 0; y < raster.height; y++) {
    mask.setRange(
      y * width,
      (y + 1) * width,
      raster.mask,
      y * raster.width + from,
    );
  }
  return Sprite(width, raster.height, mask);
}

/// [sprite] thickened by [by] pixels on every side.
Sprite _grow(Sprite sprite, int by) {
  final width = sprite.width + by * 2;
  final height = sprite.height + by * 2;
  // Widen along rows, then along columns.
  final across = Uint8List(width * sprite.height);
  for (var y = 0; y < sprite.height; y++) {
    for (var x = 0; x < width; x++) {
      var most = 0;
      final from = max(0, x - by * 2);
      final to = min(sprite.width - 1, x);
      for (var s = from; s <= to; s++) {
        most = max(most, sprite.mask[y * sprite.width + s]);
      }
      across[y * width + x] = most;
    }
  }
  final out = Uint8List(width * height);
  for (var y = 0; y < height; y++) {
    final from = max(0, y - by * 2);
    final to = min(sprite.height - 1, y);
    for (var x = 0; x < width; x++) {
      var most = 0;
      for (var s = from; s <= to; s++) {
        most = max(most, across[s * width + x]);
      }
      out[y * width + x] = most;
    }
  }
  return Sprite(width, height, out);
}

/// Only the outline around the letter shape.
Sprite _ring(Sprite sprite, int by) {
  final grown = _grow(sprite, by);
  for (var y = 0; y < sprite.height; y++) {
    for (var x = 0; x < sprite.width; x++) {
      final i = (y + by) * grown.width + x + by;
      grown.mask[i] = max(0, grown.mask[i] - sprite.mask[y * sprite.width + x]);
    }
  }
  return grown;
}
