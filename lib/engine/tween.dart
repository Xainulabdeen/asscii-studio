import 'dart:math';
import 'dart:typed_data';

import 'ascii_renderer.dart';

/// The picture [t] of the way from [a] to [b], for footage with fewer frames
/// than the video wants. Things are moved part of the way, not faded across:
/// how far each patch travels is found first, then it is drawn that far along.
Uint8List between(RawFrame a, RawFrame b, double t) {
  final w = a.width, h = a.height;
  final nearer = t < 0.5 ? a : b;
  if (w < 32 || h < 32) return Uint8List.fromList(nearer.rgba);

  final first = _levels(a), second = _levels(b);

  // From the smallest copies to the largest, each search starting from what
  // the one before found.
  var motion = _Motion.zero(first.last);
  for (var level = first.length - 1; level >= 0; level--) {
    motion = _search(
      first[level],
      second[level],
      motion,
      reach: level == first.length - 1 ? 4 : 2,
    );
  }
  motion.settle();

  // Which of the nearby movements explains each patch of the new picture.
  final old = first.first, next = second.first;
  final columns = motion.columns, rows = motion.rows;
  final count = columns * rows;
  // In pixels of the full picture, 8 bits finer: where to read [a] and [b].
  final ax = Int32List(count), ay = Int32List(count);
  final bx = Int32List(count), by = Int32List(count);
  final trust = Int32List(count);
  var lost = 0;
  for (var row = 0; row < rows; row++) {
    for (var column = 0; column < columns; column++) {
      final x = column * _block, y = row * _block;
      var best = 1 << 30, matched = 1 << 30, vx = 0, vy = 0;
      void weigh(int dx, int dy) {
        final back = -(t * dx).round(), up = -(t * dy).round();
        final sad = _difference(
          old,
          next,
          x + back,
          y + up,
          x + back + dx,
          y + up + dy,
        );
        final cost = sad + 3 * (dx.abs() + dy.abs());
        if (cost < best) {
          best = cost;
          matched = sad;
          vx = dx;
          vy = dy;
        }
      }

      weigh(0, 0);
      for (var j = max(0, row - 1); j <= min(rows - 1, row + 1); j++) {
        for (
          var i = max(0, column - 1);
          i <= min(columns - 1, column + 1);
          i++
        ) {
          weigh(motion.x[j * columns + i], motion.y[j * columns + i]);
        }
      }
      final at = row * columns + column;
      // Half-size movement, so twice as far in the full picture.
      ax[at] = (-t * vx * 2 * 256).round();
      ay[at] = (-t * vy * 2 * 256).round();
      bx[at] = ((1 - t) * vx * 2 * 256).round();
      by[at] = ((1 - t) * vy * 2 * 256).round();
      final each = matched ~/ (_block * _block);
      trust[at] = ((36 - each) * 256 ~/ 22).clamp(0, 256);
      if (trust[at] == 0) lost++;
    }
  }
  // A cut to another scene: there is nothing to move.
  if (lost > count * 0.6) return Uint8List.fromList(nearer.rgba);

  return _draw(a, b, t, columns, rows, ax, ay, bx, by, trust);
}

/// The side of a searched patch, in pixels of whichever copy is searched.
const _block = 8;

/// A grey copy of a frame.
class _Plane {
  _Plane(this.width, this.height) : grey = Uint8List(width * height);

  final int width;
  final int height;
  final Uint8List grey;

  _Plane half() {
    final out = _Plane(width >> 1, height >> 1);
    for (var y = 0; y < out.height; y++) {
      final top = y * 2 * width, under = top + width;
      for (var x = 0; x < out.width; x++) {
        out.grey[y * out.width + x] =
            (grey[top + x * 2] +
                grey[top + x * 2 + 1] +
                grey[under + x * 2] +
                grey[under + x * 2 + 1] +
                2) >>
            2;
      }
    }
    return out;
  }
}

/// Half, quarter and eighth size copies, largest first.
List<_Plane> _levels(RawFrame frame) {
  final w = frame.width, rgba = frame.rgba;
  final half = _Plane(w >> 1, frame.height >> 1);
  for (var y = 0; y < half.height; y++) {
    var o = y * 2 * w * 4;
    for (var x = 0; x < half.width; x++, o += 8) {
      half.grey[y * half.width + x] =
          (77 * (rgba[o] + rgba[o + w * 4]) +
              150 * (rgba[o + 1] + rgba[o + w * 4 + 1]) +
              29 * (rgba[o + 2] + rgba[o + w * 4 + 2])) >>
          9;
    }
  }
  final levels = [half];
  while (levels.length < 3 && min(levels.last.width, levels.last.height) >= 32) {
    levels.add(levels.last.half());
  }
  return levels;
}

/// How far each patch of a grid moves.
class _Motion {
  _Motion(this.columns, this.rows)
    : x = Int32List(columns * rows),
      y = Int32List(columns * rows);

  _Motion.zero(_Plane plane)
    : this((plane.width + _block - 1) ~/ _block,
          (plane.height + _block - 1) ~/ _block);

  final int columns;
  final int rows;
  final Int32List x;
  final Int32List y;

  /// Replaces each movement with the middle one of its neighbourhood, so a
  /// patch that matched by chance follows the rest.
  void settle() {
    for (final list in [x, y]) {
      final before = Int32List.fromList(list);
      final near = Int32List(9);
      for (var row = 1; row < rows - 1; row++) {
        for (var column = 1; column < columns - 1; column++) {
          var n = 0;
          for (var j = -1; j <= 1; j++) {
            for (var i = -1; i <= 1; i++) {
              final value = before[(row + j) * columns + column + i];
              var k = n++;
              while (k > 0 && near[k - 1] > value) {
                near[k] = near[k - 1];
                k--;
              }
              near[k] = value;
            }
          }
          list[row * columns + column] = near[4];
        }
      }
    }
  }
}

/// How unlike the patch of [a] at (ax, ay) and that of [b] at (bx, by) are.
int _difference(_Plane a, _Plane b, int ax, int ay, int bx, int by) {
  final w = a.width, h = a.height, one = a.grey, two = b.grey;
  var sum = 0;
  if (ax >= 0 &&
      ay >= 0 &&
      bx >= 0 &&
      by >= 0 &&
      ax <= w - _block &&
      bx <= w - _block &&
      ay <= h - _block &&
      by <= h - _block) {
    var p = ay * w + ax, q = by * w + bx;
    for (var j = 0; j < _block; j++, p += w, q += w) {
      for (var i = 0; i < _block; i++) {
        final d = one[p + i] - two[q + i];
        sum += d < 0 ? -d : d;
      }
    }
    return sum;
  }
  for (var j = 0; j < _block; j++) {
    final p = (ay + j).clamp(0, h - 1) * w, q = (by + j).clamp(0, h - 1) * w;
    for (var i = 0; i < _block; i++) {
      final d =
          one[p + (ax + i).clamp(0, w - 1)] - two[q + (bx + i).clamp(0, w - 1)];
      sum += d < 0 ? -d : d;
    }
  }
  return sum;
}

/// Where each patch of [a] went in [b], looking within [reach] of the best
/// guess from [coarse], the same search on copies half the size.
_Motion _search(_Plane a, _Plane b, _Motion coarse, {required int reach}) {
  final out = _Motion.zero(a);
  for (var row = 0; row < out.rows; row++) {
    for (var column = 0; column < out.columns; column++) {
      final x = column * _block, y = row * _block;
      final i = min(coarse.columns - 1, column >> 1);
      final j = min(coarse.rows - 1, row >> 1);
      final px = coarse.x[j * coarse.columns + i] * 2;
      final py = coarse.y[j * coarse.columns + i] * 2;
      var best = 1 << 30, vx = 0, vy = 0;
      void weigh(int dx, int dy) {
        // Among equal matches, the one that agrees with the guess.
        final cost =
            _difference(a, b, x, y, x + dx, y + dy) +
            4 * ((dx - px).abs() + (dy - py).abs()) +
            (dx.abs() + dy.abs());
        if (cost < best) {
          best = cost;
          vx = dx;
          vy = dy;
        }
      }

      weigh(0, 0);
      weigh(px, py);
      for (final (di, dj) in const [(-1, 0), (1, 0), (0, -1), (0, 1)]) {
        final ni = i + di, nj = j + dj;
        if (ni < 0 || nj < 0 || ni >= coarse.columns || nj >= coarse.rows) {
          continue;
        }
        weigh(
          coarse.x[nj * coarse.columns + ni] * 2,
          coarse.y[nj * coarse.columns + ni] * 2,
        );
      }
      final cx = vx, cy = vy;
      for (var dy = -reach; dy <= reach; dy++) {
        for (var dx = -reach; dx <= reach; dx++) {
          if (dx != 0 || dy != 0) weigh(cx + dx, cy + dy);
        }
      }
      out.x[row * out.columns + column] = vx;
      out.y[row * out.columns + column] = vy;
    }
  }
  return out;
}

/// Draws the new picture, reading both frames along each pixel's movement,
/// which is blended between the patches around it.
Uint8List _draw(
  RawFrame a,
  RawFrame b,
  double t,
  int columns,
  int rows,
  Int32List ax,
  Int32List ay,
  Int32List bx,
  Int32List by,
  Int32List trust,
) {
  final w = a.width, h = a.height;
  final from = _words(a), to = _words(b);
  final out = Uint32List(w * h);
  final part = (t * 256).round();
  final early = t < 0.5;
  // A patch is this wide in the full picture.
  const side = _block * 2;

  // For each column of pixels, the two patches it lies between.
  final left = Int32List(w), right = Int32List(w), across = Int32List(w);
  for (var x = 0; x < w; x++) {
    final at = ((x + 0.5) / side - 0.5).clamp(0.0, columns - 1.0);
    left[x] = at.floor();
    right[x] = min(columns - 1, at.floor() + 1);
    across[x] = ((at - at.floor()) * 256).round();
  }

  final fields = [ax, ay, bx, by, trust];
  final rowOf = [for (var i = 0; i < 5; i++) Int32List(columns)];
  final lineAx = rowOf[0], lineAy = rowOf[1];
  final lineBx = rowOf[2], lineBy = rowOf[3], lineTrust = rowOf[4];

  var o = 0;
  for (var y = 0; y < h; y++) {
    final at = ((y + 0.5) / side - 0.5).clamp(0.0, rows - 1.0);
    final top = at.floor(), under = min(rows - 1, top + 1);
    final down = ((at - top) * 256).round();
    for (var f = 0; f < 5; f++) {
      final field = fields[f], line = rowOf[f];
      for (var c = 0; c < columns; c++) {
        line[c] =
            (field[top * columns + c] * (256 - down) +
                field[under * columns + c] * down) >>
            8;
      }
    }

    for (var x = 0; x < w; x++, o++) {
      final i = left[x], j = right[x], k = across[x], m = 256 - k;
      var sx = x + ((lineAx[i] * m + lineAx[j] * k + 32768) >> 16);
      var sy = y + ((lineAy[i] * m + lineAy[j] * k + 32768) >> 16);
      if (sx < 0) sx = 0;
      if (sx >= w) sx = w - 1;
      if (sy < 0) sy = 0;
      if (sy >= h) sy = h - 1;
      final one = from[sy * w + sx];
      sx = x + ((lineBx[i] * m + lineBx[j] * k + 32768) >> 16);
      sy = y + ((lineBy[i] * m + lineBy[j] * k + 32768) >> 16);
      if (sx < 0) sx = 0;
      if (sx >= w) sx = w - 1;
      if (sy < 0) sy = 0;
      if (sy >= h) sy = h - 1;
      final two = to[sy * w + sx];

      // Where the two disagree, something was uncovered: take one of them
      // rather than showing both faintly.
      final apart =
          ((one & 0xFF) - (two & 0xFF)).abs() +
          (((one >> 8) & 0xFF) - ((two >> 8) & 0xFF)).abs() +
          (((one >> 16) & 0xFF) - ((two >> 16) & 0xFF)).abs();
      var colour = apart > 96 ? (early ? one : two) : _mix(one, two, part);

      // A still pixel beside something moving stays where it is.
      final still = from[o], after = to[o];
      final unmoved =
          ((still & 0xFF) - (after & 0xFF)).abs() +
          (((still >> 8) & 0xFF) - ((after >> 8) & 0xFF)).abs() +
          (((still >> 16) & 0xFF) - ((after >> 16) & 0xFF)).abs();
      if (unmoved + 12 < apart) {
        colour = _mix(still, after, part);
      } else {
        final sure = (lineTrust[i] * m + lineTrust[j] * k) >> 8;
        if (sure < 256) colour = _mix(early ? still : after, colour, sure);
      }
      out[o] = colour;
    }
  }
  return out.buffer.asUint8List();
}

/// A frame as one number a pixel.
Uint32List _words(RawFrame frame) {
  final rgba = frame.rgba;
  final aligned = rgba.offsetInBytes % 4 == 0 ? rgba : Uint8List.fromList(rgba);
  return aligned.buffer.asUint32List(
    aligned.offsetInBytes,
    frame.width * frame.height,
  );
}

/// [part] 256ths of the way from one opaque pixel to another.
int _mix(int one, int two, int part) {
  final rest = 256 - part;
  final redBlue =
      (((one & 0x00FF00FF) * rest + (two & 0x00FF00FF) * part) >> 8) &
      0x00FF00FF;
  final green =
      (((one & 0x0000FF00) * rest + (two & 0x0000FF00) * part) >> 8) &
      0x0000FF00;
  return 0xFF000000 | redBlue | green;
}
