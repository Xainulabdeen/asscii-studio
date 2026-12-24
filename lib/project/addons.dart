import 'dart:math';

import 'project.dart';

/// The ASCII animations. Each one draws characters into a small grid for a
/// given moment, so the preview, the export and the library cards all match.

/// Every character an add-on may use.
const addonCharset =
    r""" .:-=+*#%@oO0|/\()<>^v~'`",_;xX{}[]!?&$AVWwMmUuTtYy8""";

/// One character placed on the grid. Positions may fall between cells.
class Mark {
  const Mark(this.column, this.row, this.char, this.colour, [this.alpha = 1]);

  final double column;
  final double row;
  final String char;
  final int colour;
  final double alpha;
}

/// Grid size of each add-on. Cells are 1.7 times taller than wide.
({int columns, int rows}) addonGrid(AddonKind kind) => switch (kind) {
  AddonKind.star => (columns: 22, rows: 11),
  AddonKind.fish => (columns: 34, rows: 9),
  AddonKind.butterfly => (columns: 28, rows: 12),
  AddonKind.grass => (columns: 48, rows: 9),
  AddonKind.flower => (columns: 19, rows: 14),
  AddonKind.heartPop => (columns: 27, rows: 13),
  AddonKind.heartBeat => (columns: 23, rows: 11),
  AddonKind.smiley => (columns: 23, rows: 13),
  AddonKind.brokenHeart => (columns: 29, rows: 13),
  AddonKind.rain => (columns: 40, rows: 18),
  AddonKind.confetti => (columns: 40, rows: 18),
  AddonKind.fireworks => (columns: 31, rows: 17),
};

/// How long a new one lasts.
Duration addonDefaultLength(AddonKind kind) =>
    Duration(seconds: kind == AddonKind.heartPop ? 2 : 3);

/// A damped spring from 0 to 1, overshooting once or twice.
double spring(double t) =>
    t <= 0 ? 0 : (1 - exp(-7 * t) * cos(13 * t)).toDouble();

const _white = 0xFFFFFFFF;
const _red = 0xFFFF4D6D;
const _pink = 0xFFFF8FAB;
const _green = 0xFF4ADE80;
const _darkGreen = 0xFF22A05A;
const _yellow = 0xFFFBBF24;
const _cyan = 0xFF22D3EE;
const _blue = 0xFF7AA2F7;

/// A steady pseudo-random number in 0..1 for [i].
double _noise(int i) {
  final x = sin(i * 127.1 + 311.7) * 43758.5453;
  return x - x.floorToDouble();
}

/// Draws [kind] at [t] seconds into its life of [duration] seconds. [tint]
/// replaces the natural colours unless it is white.
List<Mark> addonMarks(AddonKind kind, double t, double duration, int tint) {
  final grid = addonGrid(kind);
  final marks = <Mark>[];
  int colour(int natural) => tint == _white ? natural : tint;
  void put(num column, num row, String char, int natural, [double alpha = 1]) {
    if (char == ' ' || alpha <= 0.02) return;
    marks.add(
      Mark(
        column.toDouble(),
        row.toDouble(),
        char,
        colour(natural),
        alpha.clamp(0.0, 1.0),
      ),
    );
  }

  /// Lines of art with their left top at ([column], [row]).
  void art(List<String> lines, num column, num row, int natural) {
    for (var y = 0; y < lines.length; y++) {
      for (var x = 0; x < lines[y].length; x++) {
        put(column + x, row + y, lines[y][x], natural);
      }
    }
  }

  final w = grid.columns, h = grid.rows;
  final cx = (w - 1) / 2, cy = (h - 1) / 2;

  /// Fills a heart of [scale] 0..1.2; [split] pulls the halves apart.
  void heart(double scale, int natural, {double split = 0, double drop = 0}) {
    if (scale <= 0.05) return;
    for (var row = 0; row < h; row++) {
      for (var column = 0; column < w; column++) {
        final x = (column - cx) / (min(w, 27) * 0.36 * scale);
        final y = (cy - row) / (h * 0.40 * scale) + 0.12;
        final a = x * x + y * y - 1;
        final v = a * a * a - x * x * y * y * y;
        if (v > 0) continue;
        final side = column < cx ? -1.0 : 1.0;
        // A jagged crack down the middle once the halves separate.
        if (split > 0) {
          final crack = cx + (row.isEven ? 1 : -1);
          if ((column - crack).abs() < 0.8) continue;
        }
        final char = v > -0.03 ? '*' : (v > -0.25 ? '%' : '@');
        put(
          column + side * split * 4,
          row + drop * (1 + (side > 0 ? 0.4 : 0)),
          char,
          natural,
        );
      }
    }
  }

  switch (kind) {
    case AddonKind.star:
      for (var i = 0; i < 14; i++) {
        final phase = (t * (0.7 + _noise(i) * 0.9) + _noise(i + 40)) % 1;
        final glow = sin(phase * pi);
        final column = 1 + _noise(i + 7) * (w - 3);
        final row = 1 + _noise(i + 19) * (h - 3);
        final char = glow > 0.85 ? '*' : (glow > 0.55 ? '+' : '.');
        final tone = i % 4 == 0 ? _yellow : _white;
        put(column, row, char, tone, glow);
        if (glow > 0.92) {
          put(column - 1, row, '-', tone, 0.7);
          put(column + 1, row, '-', tone, 0.7);
          put(column, row - 1, '|', tone, 0.7);
          put(column, row + 1, '|', tone, 0.7);
        }
      }

    case AddonKind.fish:
      // Crosses its box, bobbing, with the tail beating.
      final across = (t / max(1.0, min(duration, 4.0))) % 1;
      final x = -10 + across * (w + 10);
      final y = 3 + sin(t * 3) * 1.2;
      final tail = (t * 6).floor().isEven;
      art([
        tail ? r'\    ___' : r'     ___',
        tail ? r' \_/    o\_' : r'>-_/    o\_',
        tail ? r' / \_  )  _>' : r'>- \_  )  _>',
        tail ? r'/    \___/' : r'     \___/',
      ], x, y, _cyan);
      for (var i = 0; i < 3; i++) {
        final rise = (t * 1.4 + i / 3) % 1;
        put(
          x + 13 + i + sin(t * 4 + i),
          y + 1 - rise * 4,
          rise > 0.6 ? 'O' : 'o',
          _blue,
          1 - rise,
        );
      }

    case AddonKind.butterfly:
      final x = cx - 5 + sin(t * 1.7) * 7;
      final y = cy - 2 + sin(t * 3.1) * 2.2;
      final frame = const [0, 1, 2, 1][(t * 10).floor() % 4];
      const wings = [
        [r' __   __', r'(  \ /  )', r' \  V  /', r' /  |  \', r'(__/ \__)'],
        [r'  _   _', r' ( \ / )', r'  \ V /', r'  / | \', r' (_/ \_)'],
        [r'    . .', r'    \ /', r'     V', r'     |', r'    ^ ^'],
      ];
      art(wings[frame], x, y, _yellow);

    case AddonKind.grass:
      for (var column = 0; column < w; column++) {
        final height = 3 + (_noise(column) * (h - 3)).floor();
        // A gust travels along the lawn.
        final sway = sin(t * 2.4 - column * 0.23) + 0.3 * sin(t * 5 + column);
        final grown = spring(t * 1.4 - _noise(column + 9) * 0.4);
        final blades = (height * grown).round();
        for (var i = 0; i < blades; i++) {
          final bend = sway * pow(i / h, 1.5) * 4;
          final tip = i == blades - 1;
          put(
            column + bend,
            h - 1 - i,
            bend > 0.55
                ? '/'
                : bend < -0.55
                ? r'\'
                : (tip ? "'" : '|'),
            column % 3 == 0 ? _darkGreen : _green,
          );
        }
      }

    case AddonKind.flower:
      final grow = (t / max(0.8, duration * 0.7)).clamp(0.0, 1.0);
      final stem = (min(1.0, grow / 0.6) * 8).round();
      final base = h - 1;
      final sway = sin(t * 2) * 0.6;
      art(['~^~^~^~^~'], cx - 4, base, _darkGreen);
      for (var i = 1; i <= stem; i++) {
        put(cx + sway * i / 8, base - i, '|', _green);
      }
      if (stem > 3) art([r'\_'], cx - 2, base - 3, _green);
      if (stem > 5) art([r'_/'], cx + 1, base - 5, _green);
      final bloom = spring((grow - 0.6) * 2.2);
      final top = base - stem;
      final head = cx + sway * stem / 8;
      if (grow > 0.45 && bloom <= 0.05) put(head, top - 1, '0', _pink);
      if (bloom > 0.05) {
        for (var i = 0; i < 8; i++) {
          final angle = i * pi / 4 + sin(t) * 0.12;
          for (final (reach, char) in [(2.0, '@'), (3.6, 'o')]) {
            put(
              head + cos(angle) * reach * bloom * 1.5,
              top - 2 + sin(angle) * reach * bloom * 0.75,
              char,
              _pink,
            );
          }
        }
        put(head, top - 2, '@', _yellow);
        put(head - 1, top - 2, '(', _yellow);
        put(head + 1, top - 2, ')', _yellow);
      }

    case AddonKind.heartPop:
      heart(spring(t * 1.6) * 0.82, _red);
      final burst = (t - 0.18) * 1.7;
      if (burst > 0 && burst < 1) {
        for (var i = 0; i < 14; i++) {
          final angle = i * 2 * pi / 14;
          final reach = 4 + 9 * (1 - pow(1 - burst, 3));
          put(
            cx + cos(angle) * reach * 1.25,
            cy + sin(angle) * reach * 0.62,
            i.isEven ? '*' : '+',
            _pink,
            1 - burst,
          );
        }
      }

    case AddonKind.heartBeat:
      // Lub-dub, then rest.
      final beat = t % 0.9;
      double thump(double at) => exp(-pow((beat - at) * 14, 2).toDouble());
      heart(0.68 + 0.36 * thump(0.08) + 0.26 * thump(0.3), _red);

    case AddonKind.smiley:
      final pop = spring(t * 1.5);
      final bounce = -(sin(t * 4).abs()) * 1.2;
      final rx = 9.5 * pop, ry = 5.2 * pop;
      if (rx > 1) {
        final mid = cy + bounce * 0.6 + 0.6;
        for (var i = 0; i < 44; i++) {
          final angle = i * 2 * pi / 44;
          put(
            (cx + cos(angle) * rx).round(),
            (mid + sin(angle) * ry).round(),
            '#',
            _yellow,
          );
        }
        // Winks every couple of seconds.
        final wink = t % 2 > 1.7;
        put(cx - 3.5 * pop, mid - 2 * pop, 'O', _yellow);
        put(cx + 3.5 * pop, mid - 2 * pop, wink ? '-' : 'O', _yellow);
        for (var i = -5; i <= 5; i++) {
          final dip = (1 - (i * i) / 25.0) * 2;
          put(cx + i * pop, mid + (0.6 + dip) * pop, i.abs() == 5 ? '\'' : '=',
              _yellow);
        }
      }

    case AddonKind.brokenHeart:
      final snap = max(0.0, t - 0.7);
      final shake = t > 0.35 && t < 0.7 ? sin(t * 70) * 0.5 : 0.0;
      if (snap == 0) {
        heart(spring(t * 2) * 0.82 + shake * 0.03, _red);
      } else {
        heart(
          0.82,
          _red,
          split: min(1.0, spring(snap * 1.2)) * 0.75,
          drop: min(3.0, snap * snap * 1.6),
        );
      }

    case AddonKind.rain:
      for (var i = 0; i < 46; i++) {
        final speed = 1.1 + _noise(i + 3) * 0.7;
        final fall = (t * speed + _noise(i + 11)) % 1;
        final column = _noise(i) * (w - 1);
        final row = fall * (h - 2);
        put(column - fall * 2, row, '/', _blue, 0.9);
        put(column - fall * 2 + 0.6, row - 1, "'", _blue, 0.45);
        // Splash where it lands.
        if (fall > 0.9) {
          final age = (fall - 0.9) / 0.1;
          put(column - 3 - age, h - 1, '.', _cyan, 1 - age);
          put(column - 1 + age, h - 1, '.', _cyan, 1 - age);
        }
      }

    case AddonKind.confetti:
      const tones = [_red, _yellow, _green, _cyan, _pink, _blue];
      for (var i = 0; i < 70; i++) {
        final delay = _noise(i + 5) * 0.35;
        if (t <= delay) continue;
        final age = (t - delay) % 1.8;
        // Thrown up from below, pulled down by gravity, slowed by air.
        final vx = (_noise(i) - 0.5) * 60;
        final vy = -(18 + _noise(i + 17) * 16);
        final drag = (1 - exp(-1.6 * age)) / 1.6;
        final x = cx + vx * drag + sin(age * 6 + i) * 0.8;
        final y = h - 1 + vy * drag + 7.5 * age * age;
        if (y > h) continue;
        put(x, y, r'*+x#o~'[(i + (age * 8).floor()) % 6], tones[i % 6]);
      }

    case AddonKind.fireworks:
      const tones = [_yellow, _cyan, _pink, _green];
      final cycle = (t / 1.3).floor();
      final age = t % 1.3;
      final tone = tones[cycle % 4];
      final bx = cx + (_noise(cycle) - 0.5) * 8;
      final by = cy - 2 + (_noise(cycle + 2) - 0.5) * 3;
      if (age < 0.35) {
        final p = age / 0.35;
        final y = h - 1 - (h - 1 - by) * (1 - pow(1 - p, 2));
        put(bx, y, '^', tone);
        put(bx, y + 1, '|', tone, 0.6);
        put(bx, y + 2, '.', tone, 0.3);
      } else {
        final p = age - 0.35;
        for (var i = 0; i < 24; i++) {
          final angle = i * 2 * pi / 24;
          final power = i.isEven ? 1.0 : 0.62;
          final reach = 13 * power * (1 - exp(-4 * p));
          put(
            bx + cos(angle) * reach,
            by + sin(angle) * reach * 0.6 + 5 * p * p,
            p < 0.25 ? '@' : (p < 0.55 ? '*' : '.'),
            tone,
            1 - p / 0.95,
          );
        }
      }
  }
  return marks;
}
