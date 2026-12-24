import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import 'ascii_renderer.dart';

/// Draws each character of [characters] into its own cell-sized mask.
Future<GlyphAtlas> buildGlyphAtlas(String characters, int cellWidth) async {
  final cellHeight = cellHeightFor(cellWidth);
  final glyphs = characters.isEmpty
      ? const [' ']
      : [for (final rune in characters.runes) String.fromCharCode(rune)];

  final cache = <String, Uint8List>{};
  for (final glyph in glyphs) {
    cache[glyph] ??= await _rasterize(glyph, cellWidth, cellHeight);
  }
  return GlyphAtlas(cellWidth, cellHeight, [for (final g in glyphs) cache[g]!]);
}

Future<Uint8List> _rasterize(String glyph, int width, int height) async {
  final painter = TextPainter(
    text: TextSpan(
      text: glyph,
      style: TextStyle(
        color: const Color(0xFFFFFFFF),
        fontFamily: 'monospace',
        fontFamilyFallback: const ['Consolas', 'Menlo', 'Courier New'],
        fontSize: width * 1.6,
        fontWeight: FontWeight.w700,
        height: 1,
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();

  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.clipRect(Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()));
  painter.paint(
    canvas,
    Offset((width - painter.width) / 2, (height - painter.height) / 2),
  );
  final picture = recorder.endRecording();
  final image = await picture.toImage(width, height);
  final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  picture.dispose();
  image.dispose();
  painter.dispose();

  final mask = Uint8List(width * height);
  for (var i = 0; i < mask.length; i++) {
    mask[i] = data!.getUint8(i * 4 + 3);
  }
  return mask;
}
