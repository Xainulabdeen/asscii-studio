import 'dart:math';

import 'package:flutter/material.dart';

import 'iso.dart';
import 'theme.dart';

/// How the app works, drawn as an exploded isometric assembly.
class ExplodedView extends StatelessWidget {
  const ExplodedView({super.key});

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      label:
          'How it works: a source frame is sampled into a grid, turned into '
          'characters and rendered to a file.',
      child: LayoutBuilder(
        builder: (context, box) => TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: still ? Duration.zero : const Duration(milliseconds: 1100),
          curve: Curves.easeInOutCubic,
          builder: (context, spread, _) => CustomPaint(
            size: box.biggest,
            painter: _ExplodedPainter(spread, annotate: box.maxWidth >= 860),
          ),
        ),
      ),
    );
  }
}

const _notes = [
  // Bottom plate first.
  ('RENDERED FILE', 'MP4 with its sound, or PNG.\nMade on this computer.'),
  ('GLYPH MATRIX', 'Shading characters, or your\nown words spelled out.'),
  ('SAMPLING GRID', '40 to 240 cells across.\nYou decide the depth.'),
  ('SOURCE FRAME', 'Any video or picture.\nKeep up to 15 seconds.'),
];

const _width = 200.0, _depth = 130.0;
const _cellWidth = 10.0, _cellHeight = 13.0;
const _ramp = ' .:-=+*#%@';

/// The little landscape every plate shows: a sun and two peaks.
const _sun = Offset(152, 36);
const _ground = 112.0;
const _peaks = [
  // Left foot, summit, right foot.
  (Offset(18, _ground), Offset(72, 40), Offset(126, _ground)),
  (Offset(100, _ground), Offset(144, 70), Offset(186, _ground)),
];

/// Brightness of the landscape from 0 to 1.
double _scene(double x, double y) {
  if ((Offset(x, y) - _sun).distance < 21) return 1;
  if (y > _ground) return 0.34;
  for (final (left, top, right) in _peaks) {
    if (y < top.dy) continue;
    final t = (y - top.dy) / (_ground - top.dy);
    if (x >= top.dx + (left.dx - top.dx) * t &&
        x <= top.dx + (right.dx - top.dx) * t) {
      return x < top.dx ? 0.75 : 0.55;
    }
  }
  return 0.14;
}

final _glyphs = <(String, Color), TextPainter>{};

TextPainter _glyph(String character, Color color) => _glyphs.putIfAbsent(
  (character, color),
  () => TextPainter(
    text: TextSpan(
      text: character,
      style: monoStyle(size: 12, color: color),
    ),
    textDirection: TextDirection.ltr,
  )..layout(),
);

class _ExplodedPainter extends CustomPainter {
  const _ExplodedPainter(this.spread, {required this.annotate});

  final double spread;
  final bool annotate;

  @override
  void paint(Canvas canvas, Size size) {
    const fullGap = 80.0, thick = 3.0, base = 16.0;
    const wide = (_width + _depth) * Iso.across;
    const tall = (_width + _depth) / 2 + fullGap * 3 + thick;

    final side = annotate ? 250.0 : 16.0;
    final unit = max(
      0.2,
      min(1.45, min((size.width - side * 2) / wide, size.height / (tall + 16))),
    );
    final gap = 24 + (fullGap - 24) * spread;
    final top = gap * 3 + thick;
    final iso = Iso(
      Offset(
        size.width / 2 - (_width - _depth) * Iso.across / 2 * unit,
        size.height / 2 - ((_width + _depth) / 2 - top) / 2 * unit,
      ),
      unit,
    );

    final line = Paint()
      ..style = PaintingStyle.stroke
      ..color = Tokens.text;
    final faint = Paint()
      ..style = PaintingStyle.stroke
      ..color = Tokens.lineStrong;

    for (var layer = 0; layer < 4; layer++) {
      final z = layer == 0 ? 0.0 : gap * layer;
      final height = layer == 0 ? base : thick;

      if (layer > 0) {
        final below = layer == 1 ? base : gap * (layer - 1) + thick;
        for (final (x, y) in [(0.0, _depth), (_width, _depth), (_width, 0.0)]) {
          _dashed(canvas, iso(x, y, below), iso(x, y, z), faint);
        }
      }
      iso.box(
        canvas,
        width: _width,
        depth: _depth,
        z: z,
        height: height,
        line: Tokens.text,
        fill: Tokens.canvas.withValues(alpha: layer == 0 ? 1 : 0.86),
      );
      iso.onPlane(canvas, z + height, () {
        switch (layer) {
          case 0:
            _characters(canvas, Tokens.text);
            canvas.drawRect(
              const Rect.fromLTWH(4, 4, _width - 8, _depth - 8),
              faint,
            );
          case 1:
            _characters(canvas, Tokens.muted);
          case 2:
            for (var x = _cellWidth; x < _width; x += _cellWidth) {
              canvas.drawLine(Offset(x, 0), Offset(x, _depth), faint);
            }
            for (var y = _cellHeight; y < _depth; y += _cellHeight) {
              canvas.drawLine(Offset(0, y), Offset(_width, y), faint);
            }
          case 3:
            _picture(canvas, line);
        }
      });
      // Vents on the base, as on a piece of hardware.
      if (layer == 0) {
        for (var x = 16.0; x < 64; x += 8) {
          canvas.drawLine(iso(x, _depth, 4), iso(x, _depth, 12), faint);
        }
      }
      if (annotate && spread > 0.02) {
        _annotate(canvas, size, iso, layer, z + height);
      }
    }
  }

  void _characters(Canvas canvas, Color color) {
    for (var y = 0.0; y + _cellHeight <= _depth; y += _cellHeight) {
      for (var x = 0.0; x + _cellWidth <= _width; x += _cellWidth) {
        final level = _scene(x + _cellWidth / 2, y + _cellHeight / 2);
        final character = _ramp[(level * (_ramp.length - 1)).round()];
        _glyph(character, color).paint(canvas, Offset(x + 1.5, y));
      }
    }
  }

  void _picture(Canvas canvas, Paint line) {
    canvas
      ..drawRect(const Rect.fromLTWH(8, 8, _width - 16, _depth - 16), line)
      ..drawLine(
        const Offset(8, _ground),
        const Offset(_width - 8, _ground),
        line,
      )
      ..drawCircle(_sun, 18, line);
    for (final (left, top, right) in _peaks) {
      final peak = Path()..addPolygon([left, top, right], true);
      // Filled so the nearer peak hides the one behind.
      canvas
        ..drawPath(peak, Paint()..color = Tokens.canvas)
        ..drawPath(peak, line)
        ..drawLine(top, Offset(top.dx, _ground), line);
    }
  }

  void _dashed(Canvas canvas, Offset from, Offset to, Paint paint) {
    final length = (to - from).distance;
    if (length == 0) return;
    final step = (to - from) / length;
    for (var at = 0.0; at < length; at += 7) {
      canvas.drawLine(
        from + step * at,
        from + step * min(length, at + 3),
        paint,
      );
    }
  }

  /// A leader line from a plate corner, titled above and described below.
  void _annotate(Canvas canvas, Size size, Iso iso, int layer, double z) {
    const column = 200.0;
    final onLeft = layer.isOdd;
    final anchor = onLeft ? iso(0, _depth, z) : iso(_width, 0, z);
    final halfWidth = (_width + _depth) * Iso.across / 2 * iso.unit;
    final start = onLeft
        ? max(8.0, size.width / 2 - halfWidth - column - 40)
        : min(size.width - column - 8, size.width / 2 + halfWidth + 40);

    final paint = Paint()..color = Tokens.text.withValues(alpha: spread);
    canvas
      ..drawCircle(anchor, 2.5, paint)
      ..drawLine(anchor, Offset(onLeft ? start : start + column, anchor.dy), paint);

    final (title, detail) = _notes[layer];
    final heading = TextPainter(
      text: TextSpan(
        text: '${(4 - layer).toString().padLeft(2, '0')}  $title',
        style: labelStyle(
          size: 14,
          color: Tokens.text.withValues(alpha: spread),
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: column);
    heading.paint(canvas, Offset(start, anchor.dy - heading.height - 5));

    TextPainter(
        text: TextSpan(
          text: detail,
          style: TextStyle(
            fontFamily: Tokens.body,
            fontSize: 11.5,
            height: 1.45,
            color: Tokens.muted.withValues(alpha: spread),
          ),
        ),
        textDirection: TextDirection.ltr,
      )
      ..layout(maxWidth: column)
      ..paint(canvas, Offset(start, anchor.dy + 6));
  }

  @override
  bool shouldRepaint(_ExplodedPainter old) =>
      old.spread != spread || old.annotate != annotate;
}
