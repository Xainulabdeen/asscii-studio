import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'theme.dart';

/// Isometric projection: x runs down to the right, y down to the left, z up.
class Iso {
  const Iso(this.origin, [this.unit = 1]);

  final Offset origin;
  final double unit;

  static const across = 0.8660254037844386; // cos 30°

  Offset call(double x, double y, [double z = 0]) =>
      origin + Offset((x - y) * across, (x + y) * 0.5 - z) * unit;

  Path path(List<(double, double, double)> points) => Path()
    ..addPolygon([for (final (x, y, z) in points) call(x, y, z)], true);

  /// Draws flat on the horizontal plane at height [z], in plane coordinates.
  void onPlane(Canvas canvas, double z, VoidCallback draw) {
    canvas.save();
    canvas.transform(
      Float64List.fromList([
        across * unit, 0.5 * unit, 0, 0, //
        -across * unit, 0.5 * unit, 0, 0,
        0, 0, 1, 0,
        origin.dx, origin.dy - z * unit, 0, 1,
      ]),
    );
    draw();
    canvas.restore();
  }

  /// The three visible faces of a box, filled so it covers what is behind.
  void box(
    Canvas canvas, {
    required double width,
    required double depth,
    required double z,
    required double height,
    required Color line,
    Color fill = Tokens.canvas,
    Color? top,
  }) {
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..color = line;
    final w = width, d = depth, z1 = z + height;
    for (final (face, colour) in [
      (path([(0, d, z1), (w, d, z1), (w, d, z), (0, d, z)]), fill),
      (path([(w, 0, z1), (w, d, z1), (w, d, z), (w, 0, z)]), fill),
      (path([(0, 0, z1), (w, 0, z1), (w, d, z1), (0, d, z1)]), top ?? fill),
    ]) {
      canvas
        ..drawPath(face, Paint()..color = colour)
        ..drawPath(face, stroke);
    }
  }
}

/// The app's mark: a small cube with a lit top.
class CubeMark extends StatelessWidget {
  const CubeMark({super.key, this.size = 22});

  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: CustomPaint(size: Size.square(size), painter: CubePainter()),
  );
}

class CubePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final side = size.height / 2 - 0.5;
    Iso(Offset(size.width / 2, side + 0.5)).box(
      canvas,
      width: side,
      depth: side,
      z: 0,
      height: side,
      line: Tokens.text,
      top: Tokens.text,
    );
  }

  @override
  bool shouldRepaint(CubePainter old) => false;
}

/// A faint drafting grid behind the preview.
class IsoGridPainter extends CustomPainter {
  const IsoGridPainter({this.gap = 44});

  final double gap;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = const Color(0xFF101010);
    final rise = size.width * tan(pi / 6);
    canvas.clipRect(Offset.zero & size);
    for (var y = -rise; y < size.height + rise; y += gap) {
      canvas
        ..drawLine(Offset(0, y), Offset(size.width, y + rise), paint)
        ..drawLine(Offset(0, y + rise), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(IsoGridPainter old) => old.gap != gap;
}

/// Registration marks just outside the corners of the picture.
class CornerMarksPainter extends CustomPainter {
  const CornerMarksPainter();

  @override
  void paint(Canvas canvas, Size size) {
    const out = 9.0, length = 16.0;
    final paint = Paint()..color = Tokens.lineStrong;
    for (final right in [false, true]) {
      for (final bottom in [false, true]) {
        final corner = Offset(
          right ? size.width + out : -out,
          bottom ? size.height + out : -out,
        );
        canvas
          ..drawLine(
            corner,
            corner + Offset(right ? -length : length, 0),
            paint,
          )
          ..drawLine(
            corner,
            corner + Offset(0, bottom ? -length : length),
            paint,
          );
      }
    }
  }

  @override
  bool shouldRepaint(CornerMarksPainter old) => false;
}

/// Render progress as a stack of frames that lights up from the bottom.
class FrameStackPainter extends CustomPainter {
  const FrameStackPainter(this.progress);

  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    const plates = 20, side = 80.0, gap = 7.0, thick = 2.5;
    const wide = side * 2 * Iso.across, tall = side + plates * gap + thick;
    final unit = min(size.width / wide, size.height / tall);
    final iso = Iso(
      Offset(size.width / 2, (plates * gap + thick) * unit),
      unit,
    );
    final lit = (progress * plates).floor();
    for (var i = 0; i < plates; i++) {
      iso.box(
        canvas,
        width: side,
        depth: side,
        z: i * gap,
        height: thick,
        line: i < lit ? Tokens.text : Tokens.lineStrong,
        top: i < lit ? Tokens.text : null,
      );
    }
  }

  @override
  bool shouldRepaint(FrameStackPainter old) => old.progress != progress;
}
