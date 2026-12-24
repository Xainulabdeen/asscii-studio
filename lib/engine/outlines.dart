import 'dart:math';
import 'dart:typed_data';

/// Turns areas of a grid into straight-edged shapes, as a picture is traced for
/// an illustration: each area's outline is followed, reduced to the few corners
/// that matter and filled with smooth edges.
class Outlines {
  Outlines(this.columns, this.rows) : _seen = Uint8List(columns * rows);

  /// The size of the grid traced.
  final int columns;
  final int rows;

  final Uint8List _seen;

  /// The straight edges of the last trace: x and y of one end, then the other.
  var _edges = Float32List(4096);
  var _count = 0;

  var _points = Int32List(1024);

  /// Traces the cells of [grid] that are at least [level]. Corners within
  /// [slack] cells of a straight line are dropped and shapes smaller than
  /// [least] cells left out; both grow up to [coarsen] times more where
  /// [rough] is high. Coordinates come out multiplied by [scale].
  void trace(
    Uint8List grid,
    int level, {
    required double slack,
    required double least,
    double scale = 2,
    Uint8List? rough,
    double coarsen = 0,
  }) {
    _count = 0;
    _seen.fillRange(0, _seen.length, 0);
    final w = columns, h = rows;
    bool inside(int x, int y) =>
        x >= 0 && y >= 0 && x < w && y < h && grid[y * w + x] >= level;

    // Whether an outline runs from the corner (x, y) heading [way], with the
    // shape on its right: 0 east, 1 south, 2 west, 3 north.
    bool runs(int x, int y, int way) => switch (way) {
      0 => inside(x, y) && !inside(x, y - 1),
      1 => inside(x - 1, y) && !inside(x, y),
      2 => inside(x - 1, y - 1) && !inside(x - 1, y),
      _ => inside(x, y - 1) && !inside(x - 1, y - 1),
    };

    for (var sy = 0; sy < h; sy++) {
      for (var sx = 0; sx < w; sx++) {
        if (_seen[sy * w + sx] != 0 || !runs(sx, sy, 0)) continue;

        // Round the shape once, keeping the corners where the way turns.
        var x = sx, y = sy, way = 0, n = 0;
        var area = 0;
        do {
          if (way == 0) {
            _seen[y * w + x] = 1;
            x++;
            area -= y;
          } else if (way == 1) {
            y++;
          } else if (way == 2) {
            x--;
            area += y;
          } else {
            y--;
          }
          final next = runs(x, y, (way + 1) & 3)
              ? (way + 1) & 3
              : runs(x, y, way)
              ? way
              : (way + 3) & 3;
          if (next != way) {
            if (n * 2 + 2 > _points.length) {
              _points = Int32List(_points.length * 2)..setAll(0, _points);
            }
            _points[n * 2] = x;
            _points[n * 2 + 1] = y;
            n++;
          }
          way = next;
        } while (x != sx || y != sy || way != 0);
        if (n < 3) continue;

        var grow = 1.0;
        if (rough != null && coarsen > 0) {
          var sum = 0, seen = 0;
          for (var i = 0; i < n; i += 3) {
            final px = min(w - 1, _points[i * 2]);
            final py = min(h - 1, _points[i * 2 + 1]);
            sum += rough[py * w + px];
            seen++;
          }
          grow += coarsen * sum / (seen * 255);
        }
        if (area.abs() < least * grow * grow) continue;
        _simplify(n, slack * grow, scale);
      }
    }
  }

  /// Keeps the corners of a closed outline that stand further than [slack]
  /// from the line between their neighbours, and records its edges.
  void _simplify(int n, double slack, double scale) {
    final p = _points;
    var far = 0, most = -1;
    for (var i = 1; i < n; i++) {
      final dx = p[i * 2] - p[0], dy = p[i * 2 + 1] - p[1];
      final d = dx * dx + dy * dy;
      if (d > most) {
        most = d;
        far = i;
      }
    }
    final keep = Uint8List(n);
    keep[0] = keep[far] = 1;
    // Corners are also held wherever the outline crosses a fixed grid, so a
    // small change moves only the edges beside it, not the whole shape's.
    for (var i = 1; i < n; i++) {
      if (p[i * 2] >> 4 != p[i * 2 - 2] >> 4 ||
          p[i * 2 + 1] >> 4 != p[i * 2 - 1] >> 4) {
        keep[i] = 1;
      }
    }
    final spans = <int>[];
    var held = 0;
    for (var i = 1; i <= n; i++) {
      if (i == n || keep[i] != 0) {
        spans.addAll([held, i]);
        held = i;
      }
    }
    final limit = slack * slack;
    while (spans.isNotEmpty) {
      final to = spans.removeLast(), from = spans.removeLast();
      if (to - from < 2) continue;
      final ax = p[from * 2], ay = p[from * 2 + 1];
      final bx = p[(to % n) * 2], by = p[(to % n) * 2 + 1];
      final dx = bx - ax, dy = by - ay;
      final length = dx * dx + dy * dy;
      var worst = limit;
      var at = -1;
      for (var i = from + 1; i < to; i++) {
        final ex = p[i * 2] - ax, ey = p[i * 2 + 1] - ay;
        final double off;
        if (length == 0) {
          off = (ex * ex + ey * ey).toDouble();
        } else {
          final cross = ex * dy - ey * dx;
          off = cross * cross / length;
        }
        if (off > worst) {
          worst = off;
          at = i;
        }
      }
      if (at < 0) continue;
      keep[at] = 1;
      spans.addAll([from, at, at, to]);
    }

    var last = -1, first = -1;
    for (var i = 0; i < n; i++) {
      if (keep[i] == 0) continue;
      if (last >= 0) _edge(last, i, scale);
      if (first < 0) first = i;
      last = i;
    }
    _edge(last, first, scale);
  }

  void _edge(int a, int b, double scale) {
    if (_count + 4 > _edges.length) {
      _edges = Float32List(_edges.length * 2)..setAll(0, _edges);
    }
    _edges[_count++] = _points[a * 2] * scale;
    _edges[_count++] = _points[a * 2 + 1] * scale;
    _edges[_count++] = _points[b * 2] * scale;
    _edges[_count++] = _points[b * 2 + 1] * scale;
  }

  /// Writes how much of every pixel of a [width] by [height] frame the traced
  /// shapes cover, 0 to 255. Holes stay open.
  void fill(Uint8List into, int width, int height) {
    into.fillRange(0, into.length, 0);
    // Two lines through every row of pixels: the crossings of each, together.
    final lines = height * 2;
    final starts = Int32List(lines + 1);
    final e = _edges;
    (int, int) span(int i) {
      final top = min(e[i + 1], e[i + 3]), bottom = max(e[i + 1], e[i + 3]);
      return (
        max(0, (top * 2 - 0.5).ceil()),
        min(lines, (bottom * 2 - 0.5).ceil()),
      );
    }

    for (var i = 0; i < _count; i += 4) {
      final (from, to) = span(i);
      for (var line = from; line < to; line++) {
        starts[line + 1]++;
      }
    }
    for (var line = 0; line < lines; line++) {
      starts[line + 1] += starts[line];
    }
    final crossings = Float32List(starts[lines]);
    final filled = Int32List(lines);
    for (var i = 0; i < _count; i += 4) {
      final (from, to) = span(i);
      if (from >= to) continue;
      final slope = (e[i + 2] - e[i]) / (e[i + 3] - e[i + 1]);
      for (var line = from; line < to; line++) {
        final x = e[i] + slope * ((line + 0.5) / 2 - e[i + 1]);
        // Kept in order as they arrive: there are only a few to a line.
        var at = starts[line] + filled[line]++;
        while (at > starts[line] && crossings[at - 1] > x) {
          crossings[at] = crossings[at - 1];
          at--;
        }
        crossings[at] = x;
      }
    }

    for (var line = 0; line < lines; line++) {
      final row = (line >> 1) * width;
      for (var k = starts[line]; k + 1 < starts[line + 1]; k += 2) {
        final a = crossings[k].clamp(0.0, width.toDouble());
        final b = crossings[k + 1].clamp(0.0, width.toDouble());
        final first = a.floor(), last = b.floor();
        if (first == last) {
          if (first < width) {
            into[row + first] += ((b - a) * 127).floor();
          }
          continue;
        }
        into[row + first] += ((first + 1 - a) * 127).floor();
        for (var x = first + 1; x < last; x++) {
          into[row + x] += 127;
        }
        if (last < width) into[row + last] += ((b - last) * 127).floor();
      }
    }
  }
}
