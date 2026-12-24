import 'dart:math';
import 'dart:typed_data';

import 'ascii_renderer.dart';
import 'depth.dart';
import 'look.dart';
import 'outlines.dart';

/// The colour sets of the comic look. Each has five tones from shadow to light
/// for what stands in front, five for what is behind it, two lights that catch
/// outlines from either side and the colours of the paper cut-outs.
enum ComicPalette {
  neon(
    'NEON',
    [0xFF140A33, 0xFF46168F, 0xFFC4167F, 0xFFFF5A76, 0xFFFFD9C2],
    far: [0xFF0C0B35, 0xFF1C1F78, 0xFF2E3FC4, 0xFF5B78F0, 0xFFA9D8FF],
    left: 0xFF22E0F5,
    right: 0xFFFF2E8A,
    pieces: [0xFF22D3EE, 0xFFFF2E8A, 0xFFFFD23F],
    take: 1,
  ),
  sky(
    'SKY',
    [0xFF1B0F2E, 0xFF6A1F6E, 0xFFD02C7C, 0xFFFF8A5C, 0xFFFFF0C9],
    far: [0xFF5B1660, 0xFF93217C, 0xFFC9558F, 0xFFF3B95F, 0xFFFFEBA8],
    left: 0xFFFFE27A,
    right: 0xFFFF3F9A,
    pieces: [0xFFFFD23F, 0xFF6FE7E0, 0xFFFF3F9A],
    take: 0.9,
  ),
  cinema(
    'CINEMA',
    [0xFF060822, 0xFF14247E, 0xFF5B1C93, 0xFFE8264F, 0xFFFFB08A],
    far: [0xFF03051A, 0xFF07124A, 0xFF0D2A85, 0xFF1656C8, 0xFF5AB6FF],
    left: 0xFF2BB8FF,
    right: 0xFFFF1F4B,
    pieces: [0xFFFF1F4B, 0xFF2BB8FF, 0xFF7A2BD8],
    take: 0.95,
  ),
  punk(
    'PUNK',
    [0xFF12101C, 0xFF1F35C9, 0xFFE0212E, 0xFFFF7A1A, 0xFFFFF4E0],
    far: [0xFF8D8B96, 0xFFB4B3BB, 0xFFCFCED2, 0xFFE0DFDF, 0xFFF0EEE9],
    left: 0xFF1FD1F9,
    right: 0xFFFF2E93,
    pieces: [0xFFFFC914, 0xFFFF7A1A, 0xFFFF2E93],
    take: 0.85,
  ),
  print(
    'PRINT',
    [0xFF17142A, 0xFF4A4668, 0xFF9C6F7E, 0xFFE0B08F, 0xFFFFF6E6],
    far: [0xFF2A2C4A, 0xFF55608A, 0xFF8596B0, 0xFFBFC9CC, 0xFFEDF0E6],
    left: 0xFF5AD1C9,
    right: 0xFFFF6B6B,
    pieces: [0xFFFFD166, 0xFFEF476F, 0xFF06D6A0],
    take: 0.35,
  );

  const ComicPalette(
    this.label,
    this.steps, {
    required this.far,
    required this.left,
    required this.right,
    required this.pieces,
    required this.take,
  });

  final String label;
  final List<int> steps;
  final List<int> far;
  final int left;
  final int right;
  final List<int> pieces;

  /// How strongly the tones replace the footage's own colours.
  final double take;
}

/// Every choice about the comic look. The amounts run from 0 to 1.
class ComicSettings implements LookSettings {
  const ComicSettings({
    this.palette = ComicPalette.neon,
    this.colour = 0.7,
    this.shapes = 0.45,
    this.ink = 0.55,
    this.dots = 0.55,
    this.depth = 0.85,
    this.rim = 0.7,
    this.cutouts = 0.6,
    this.sketch = 0.55,
    this.drift = 0.4,
    this.shift = 0.45,
    this.glitch = 0.25,
    this.onTwos = false,
  });

  final ComicPalette palette;
  final double colour;

  /// The size of the flat pieces the picture is cut into.
  final double shapes;
  final double ink;
  final double dots;

  /// How differently the background is drawn from what stands in front of it.
  final double depth;

  /// Two coloured lights along the edges of whatever stands in front.
  final double rim;

  /// Flat shapes of colour peeking out from behind it.
  final double cutouts;

  /// Loose pen strokes around it and across the background.
  final double sketch;

  /// A 2.5D sway for photos.
  final double drift;

  /// Colour layers printed apart, most on what is far away.
  final double shift;
  final double glitch;

  /// Twelve pictures a second, each held, as hand animation does.
  /// Off unless asked for: the video then moves as smoothly as its frame rate.
  final bool onTwos;

  /// Lettering is printed on top, so it stays crisp.
  @override
  bool get lettersInside => false;

  @override
  bool get usesDepth => depth > 0 || rim > 0 || cutouts > 0 || drift > 0;

  /// Out and back every 96 frames.
  @override
  double swayAt(double beat) => drift * 0.024 * sin(2 * pi * beat / 96);

  @override
  ComicPainter painter(int width, int height) =>
      ComicPainter(this, width, height);

  ComicSettings copyWith({
    ComicPalette? palette,
    double? colour,
    double? shapes,
    double? ink,
    double? dots,
    double? depth,
    double? rim,
    double? cutouts,
    double? sketch,
    double? drift,
    double? shift,
    double? glitch,
    bool? onTwos,
  }) => ComicSettings(
    palette: palette ?? this.palette,
    colour: colour ?? this.colour,
    shapes: shapes ?? this.shapes,
    ink: ink ?? this.ink,
    dots: dots ?? this.dots,
    depth: depth ?? this.depth,
    rim: rim ?? this.rim,
    cutouts: cutouts ?? this.cutouts,
    sketch: sketch ?? this.sketch,
    drift: drift ?? this.drift,
    shift: shift ?? this.shift,
    glitch: glitch ?? this.glitch,
    onTwos: onTwos ?? this.onTwos,
  );

  Map<String, dynamic> toJson() => {
    'palette': palette.name,
    'colour': colour,
    'shapes': shapes,
    'ink': ink,
    'dots': dots,
    'depth': depth,
    'rim': rim,
    'cutouts': cutouts,
    'sketch': sketch,
    'drift': drift,
    'shift': shift,
    'glitch': glitch,
    'onTwos': onTwos,
  };

  factory ComicSettings.fromJson(Map<String, dynamic> j) {
    // Controls a project was saved without keep their usual amounts.
    const usual = ComicSettings();
    double amount(String key, double or) => (j[key] as num?)?.toDouble() ?? or;
    return ComicSettings(
      palette: ComicPalette.values.byName(j['palette'] as String),
      colour: amount('colour', usual.colour),
      shapes: amount('shapes', usual.shapes),
      ink: amount('ink', usual.ink),
      dots: amount('dots', usual.dots),
      depth: amount('depth', usual.depth),
      rim: amount('rim', usual.rim),
      cutouts: amount('cutouts', usual.cutouts),
      sketch: amount('sketch', usual.sketch),
      drift: amount('drift', usual.drift),
      shift: amount('shift', usual.shift),
      glitch: amount('glitch', usual.glitch),
      onTwos: j['onTwos'] as bool? ?? usual.onTwos,
    );
  }
}

/// A sheet of irregular triangles over the frame: the pieces a picture is cut
/// into. Which triangle each pixel is in, and how near it is to each corner, is
/// worked out once.
class _Sheet {
  _Sheet(int width, int height, double pitch, int seed)
    : which = Int32List(width * height),
      first = Uint8List(width * height),
      second = Uint8List(width * height) {
    final columns = max(1, (width / pitch).round());
    final rows = max(1, (height / pitch).round());
    final across = columns + 1;
    x = Float64List(across * (rows + 1));
    y = Float64List(across * (rows + 1));
    for (var j = 0; j <= rows; j++) {
      for (var i = 0; i <= columns; i++) {
        final v = j * across + i;
        // Corners wander, except along the frame's own edges.
        final dx = i == 0 || i == columns ? 0 : _random(seed, v) - 0.5;
        final dy = j == 0 || j == rows ? 0 : _random(seed + 1, v) - 0.5;
        x[v] = (i + dx * 0.56) * width / columns;
        y[v] = (j + dy * 0.56) * height / rows;
      }
    }

    corners = Int32List(columns * rows * 6);
    var n = 0;
    for (var j = 0; j < rows; j++) {
      for (var i = 0; i < columns; i++) {
        final a = j * across + i, b = a + 1, c = a + across, d = c + 1;
        final list = _random(seed + 2, j * columns + i) < 0.5
            ? [a, b, c, b, d, c]
            : [a, b, d, a, d, c];
        corners.setAll(n, list);
        n += 6;
      }
    }

    for (var t = 0; t * 3 < corners.length; t++) {
      final a = corners[t * 3], b = corners[t * 3 + 1], c = corners[t * 3 + 2];
      final x0 = x[a], y0 = y[a], x1 = x[b], y1 = y[b], x2 = x[c], y2 = y[c];
      final area = (y1 - y2) * (x0 - x2) + (x2 - x1) * (y0 - y2);
      if (area.abs() < 1e-9) continue;
      final left = max(0, min(x0, min(x1, x2)).floor());
      final right = min(width, max(x0, max(x1, x2)).ceil());
      final top = max(0, min(y0, min(y1, y2)).floor());
      final bottom = min(height, max(y0, max(y1, y2)).ceil());
      for (var py = top; py < bottom; py++) {
        final cy = py + 0.5;
        for (var px = left; px < right; px++) {
          final cx = px + 0.5;
          final u = ((y1 - y2) * (cx - x2) + (x2 - x1) * (cy - y2)) / area;
          final v = ((y2 - y0) * (cx - x2) + (x0 - x2) * (cy - y2)) / area;
          if (u < -0.001 || v < -0.001 || u + v > 1.001) continue;
          final o = py * width + px;
          which[o] = t;
          final one = (u * 255).round().clamp(0, 255);
          first[o] = one;
          second[o] = (v * 255).round().clamp(0, 255 - one);
        }
      }
    }
  }

  late final Float64List x, y;

  /// Three corners for every triangle.
  late final Int32List corners;

  final Int32List which;
  final Uint8List first;
  final Uint8List second;

  int get vertices => x.length;
  int get triangles => corners.length ~/ 3;
}

/// Repaints pictures of one size as comic animation, in pure Dart so preview,
/// export threads and the browser all draw the same thing.
///
/// Each tone of the picture is traced into straight-edged shapes and laid over
/// the one below, as in a screen print: close to the footage on what stands in
/// front, simpler and bigger on the background. Around the subject go
/// two coloured rim lights, paper cut-outs and pen strokes; the background is
/// recoloured, struck with beams of light and printed out of register.
class ComicPainter implements Painter {
  ComicPainter(this.settings, this.width, this.height)
    : assert(width > 1 && height > 1);

  @override
  final ComicSettings settings;
  @override
  final int width;
  @override
  final int height;

  /// Everything is drawn relative to a 720-pixel-high frame.
  late final double _scale = min(width, height) / 720;

  late final int _w = (width + 1) >> 1;
  late final int _h = (height + 1) >> 1;

  /// The pieces that each take one hue: small on the subject, large behind.
  late final double _pitch = max(4, (10 + settings.shapes * 22) * _scale);
  late final _Sheet _fine = _Sheet(width, height, _pitch, 11);
  late final _Sheet _coarse = _Sheet(width, height, _pitch * 2.4, 47);

  /// Still larger ones, each throwing its own paper cut-out.
  late final _Sheet _blocks = _Sheet(width, height, _pitch * 6, 83);
  late final _outlines = Outlines(_w, _h);

  late final Uint8List _screen = _buildScreen();
  late final Uint8List _hue = _buildHues();
  late final Uint32List _front = _buildRamps(behind: false);
  late final Uint32List _back = _buildRamps(behind: true);

  late final _r = Uint8List(_w * _h);
  late final _g = Uint8List(_w * _h);
  late final _b = Uint8List(_w * _h);
  late final _y = Uint8List(_w * _h);
  late final _edges = Uint8List(_w * _h);
  late final _sumR = Int32List(_w * _h);
  late final _sumG = Int32List(_w * _h);
  late final _sumB = Int32List(_w * _h);
  late final _sumY = Int32List(_w * _h);
  late final _sumYY = Int32List(_w * _h);
  late final _spread = Int32List(_w * _h);
  late final _row = Int32List(_w * _h);
  late final _flat = Uint32List(width * height);

  /// How near each half-size pixel is, whether it stands in front of its
  /// surroundings, and how much it is drawn as background.
  late final _near = Uint8List(_w * _h);
  late final _stands = Uint8List(_w * _h);
  late final _far = Uint8List(_w * _h);

  /// The subject's shape at full size, cut along straight edges.
  late final _subject = Uint8List(width * height);

  /// Brightness at half size, and which of the five tones each pixel takes.
  late final _light = Uint8List(_w * _h);
  late final _tone = Uint8List(_w * _h);
  late final _toned = Uint8List(width * height);
  late final _cover = Uint8List(width * height);
  late final _piece = Int32List(width * height);

  /// Five tones for every small piece, then for every large one.
  late final _colours = Uint32List((_fine.triangles + _coarse.triangles) * 5);

  var _layered = false;

  /// [tick] times the glitches, the boil of the pen strokes and the cut-outs.
  @override
  RawFrame paint(RawFrame picture, int tick, [DepthMap? depth]) {
    assert(picture.width == width && picture.height == height);
    _layered = depth != null && settings.usesDepth;
    _halve(picture.rgba);
    _smooth();
    _findEdges();
    if (_layered) _layer(depth!);
    _weigh();
    _sortTones();
    _mix(_fine, 0, shimmer: 0);
    _mix(_coarse, _fine.triangles, shimmer: 9);
    _cut();
    _layTones();
    _decorate(tick);
    if (_layered) {
      _wedges(tick);
      _strokes(tick);
    }
    return RawFrame(_print(tick), width, height);
  }

  /// Half-size colour planes: plenty for pieces and lines, four times faster.
  void _halve(Uint8List src) {
    for (var y = 0; y < _h; y++) {
      final top = y * 2 * width * 4;
      final below = y * 2 + 1 < height ? width * 4 : 0;
      for (var x = 0; x < _w; x++) {
        final a = top + x * 8;
        final right = x * 2 + 1 < width ? 4 : 0;
        final i = y * _w + x;
        _r[i] =
            (src[a] + src[a + right] + src[a + below] + src[a + below + right]) >>
            2;
        _g[i] =
            (src[a + 1] +
                src[a + right + 1] +
                src[a + below + 1] +
                src[a + below + right + 1]) >>
            2;
        _b[i] =
            (src[a + 2] +
                src[a + right + 2] +
                src[a + below + 2] +
                src[a + below + right + 2]) >>
            2;
      }
    }
  }

  /// A Kuwahara filter: each pixel takes the average of whichever neighbouring
  /// square is calmest, which flattens texture and keeps edges sharp.
  void _smooth() {
    final radius = (3.2 * _scale).round().clamp(1, 7);
    for (var i = 0; i < _y.length; i++) {
      _y[i] = (54 * _r[i] + 183 * _g[i] + 19 * _b[i]) >> 8;
    }
    _boxSums(_r, _sumR, radius, false);
    _boxSums(_g, _sumG, radius, false);
    _boxSums(_b, _sumB, radius, false);
    _boxSums(_y, _sumY, radius, false);
    _boxSums(_y, _sumYY, radius, true);

    final count = (radius + 1) * (radius + 1);
    for (var i = 0; i < _spread.length; i++) {
      _spread[i] = count * _sumYY[i] - _sumY[i] * _sumY[i];
    }
    final share = (1 << 20) ~/ count;
    for (var y = 0; y < _h; y++) {
      final up = max(0, y - radius) * _w;
      final here = y * _w;
      for (var x = 0; x < _w; x++) {
        final left = x < radius ? 0 : x - radius;
        var best = up + left;
        var calm = _spread[best];
        if (_spread[up + x] < calm) calm = _spread[best = up + x];
        if (_spread[here + left] < calm) calm = _spread[best = here + left];
        if (_spread[here + x] < calm) best = here + x;
        final i = here + x;
        _r[i] = (_sumR[best] * share) >> 20;
        _g[i] = (_sumG[best] * share) >> 20;
        _b[i] = (_sumB[best] * share) >> 20;
      }
    }
    for (var i = 0; i < _y.length; i++) {
      _y[i] = (54 * _r[i] + 183 * _g[i] + 19 * _b[i]) >> 8;
    }
  }

  /// The sum of the square of side `radius + 1` whose top left is each pixel.
  void _boxSums(Uint8List from, Int32List to, int radius, bool squared) {
    final w = _w, h = _h;
    int value(int i) => squared ? from[i] * from[i] : from[i];
    for (var y = 0; y < h; y++) {
      final start = y * w;
      var sum = 0;
      for (var k = 0; k <= radius; k++) {
        sum += value(start + min(k, w - 1));
      }
      for (var x = 0; x < w; x++) {
        _row[start + x] = sum;
        sum += value(start + min(x + radius + 1, w - 1)) - value(start + x);
      }
    }
    for (var x = 0; x < w; x++) {
      var sum = 0;
      for (var k = 0; k <= radius; k++) {
        sum += _row[min(k, h - 1) * w + x];
      }
      for (var y = 0; y < h; y++) {
        to[y * w + x] = sum;
        sum += _row[min(y + radius + 1, h - 1) * w + x] - _row[y * w + x];
      }
    }
  }

  void _findEdges() {
    final ink = settings.ink;
    if (ink <= 0) {
      _edges.fillRange(0, _edges.length, 0);
      return;
    }
    final w = _w;
    // More ink means fainter changes get a line.
    final from = (90 + (1 - ink) * 240).round();
    for (var y = 1; y < _h - 1; y++) {
      for (var x = 1; x < w - 1; x++) {
        final i = y * w + x;
        final across =
            _y[i - w + 1] +
            2 * _y[i + 1] +
            _y[i + w + 1] -
            _y[i - w - 1] -
            2 * _y[i - 1] -
            _y[i + w - 1];
        final down =
            _y[i + w - 1] +
            2 * _y[i + w] +
            _y[i + w + 1] -
            _y[i - w - 1] -
            2 * _y[i - w] -
            _y[i - w + 1];
        final strength = (across.abs() + down.abs() - from) * 2;
        _edges[i] = strength <= 0 ? 0 : (strength > 255 ? 255 : strength);
      }
    }
  }

  /// Brightness for choosing tones: features stand out from their
  /// surroundings, and the subject and the rest are each spread over the whole
  /// range, so a face in shade still has its five tones.
  void _weigh() {
    // Sharpened against a blurred copy.
    final w = _w, h = _h;
    final radius = max(2, (7 * _scale).round());
    _boxSums(_y, _sumY, radius * 2, false);
    final side = radius * 2 + 1;
    final share = (1 << 20) ~/ (side * side);
    for (var y = 0; y < h; y++) {
      final from = max(0, y - radius) * w;
      for (var x = 0; x < w; x++) {
        final i = y * w + x;
        final around = (_sumY[from + max(0, x - radius)] * share) >> 20;
        final sharp = _y[i] + (((_y[i] - around) * 3) >> 2);
        _light[i] = sharp < 0 ? 0 : (sharp > 255 ? 255 : sharp);
      }
    }

    final front = Int32List(256), back = Int32List(256);
    var inFront = 0;
    for (var i = 0; i < _light.length; i++) {
      if (_layered && _stands[i] != 0) {
        front[_light[i]]++;
        inFront++;
      } else {
        back[_light[i]]++;
      }
    }
    final behind = _spreadOut(back, _light.length - inFront);
    final ahead = inFront * 50 > _light.length
        ? _spreadOut(front, inFront)
        : behind;
    for (var i = 0; i < _light.length; i++) {
      final levels = _layered && _stands[i] != 0 ? ahead : behind;
      _light[i] = levels[_light[i]];
    }
  }

  /// A table pulling the darkest and lightest of [total] counted pixels apart.
  Uint8List _spreadOut(Int32List counts, int total) {
    int at(double share) {
      var level = 0, seen = counts[0];
      while (seen < total * share && level < 255) {
        seen += counts[++level];
      }
      return level;
    }

    // Something of nearly one shade keeps a middle tone: the range is widened
    // on both sides of it, not only above.
    var low = at(0.03), high = at(0.97);
    if (high - low < 90) {
      low = max(0, min(165, (low + high - 90) ~/ 2));
      high = low + 90;
    }
    return Uint8List.fromList([
      for (var y = 0; y < 256; y++)
        (y * 0.3 + (y - low) * 255 / (high - low) * 0.7).round().clamp(0, 255),
    ]);
  }

  /// Finds what stands in front, and what counts as background.
  void _layer(DepthMap depth) {
    depth.spread(_near, _w, _h);

    // A fifth of the way up each row's nearness is what is behind that row.
    // The ground comes nearer row by row, and is followed. A row that leaps
    // ahead is filled by something standing there, so the level is held.
    final counts = Int32List(256);
    int share(int start, int length, double part) {
      counts.fillRange(0, 256, 0);
      for (var i = start; i < start + length; i++) {
        counts[_near[i]]++;
      }
      var level = 0, seen = counts[0];
      while (seen <= length * part && level < 255) {
        seen += counts[++level];
      }
      return level;
    }

    var behind = share(0, _w * _h, 0.12).toDouble() + 20;
    final steepest = 600 / _h;
    for (var y = 0; y < _h; y++) {
      final here = share(y * _w, _w, 0.2).toDouble();
      if (here <= behind + 45) behind = min(here, behind + steepest);
      for (var x = 0; x < _w; x++) {
        final i = y * _w + x;
        final near = _near[i];
        _stands[i] = near > 100 && near > behind + 36 ? 255 : 0;
      }
    }

    final amount = settings.depth;
    final weights = Uint8List.fromList([
      // Everything from 165 up is in front; 45 and below is fully background.
      for (var near = 0; near < 256; near++)
        (_ease((165 - near) / 120) * amount * 255).round(),
    ]);
    for (var i = 0; i < _far.length; i++) {
      _far[i] = _stands[i] != 0 ? 0 : weights[_near[i]];
    }
  }

  /// Which tone each half-size pixel takes, with stray pixels outvoted.
  void _sortTones() {
    final w = _w;
    for (var i = 0; i < _light.length; i++) {
      final level = _light[i];
      _tone[i] = level < 58
          ? 0
          : level < 104
          ? 1
          : level < 158
          ? 2
          : level < 212
          ? 3
          : 4;
    }
    final first = Uint8List.fromList(_tone);
    for (var y = 1; y < _h - 1; y++) {
      for (var x = 1; x < w - 1; x++) {
        final i = y * w + x;
        // Four bits of count for each tone.
        var votes = 0;
        for (var v = -w; v <= w; v += w) {
          votes +=
              (1 << (first[i + v - 1] << 2)) +
              (1 << (first[i + v] << 2)) +
              (1 << (first[i + v + 1] << 2));
        }
        for (var tone = 0; tone < 5; tone++) {
          if ((votes >> (tone << 2)) & 15 >= 5) {
            _tone[i] = tone;
            break;
          }
        }
      }
    }
  }

  /// Gives every piece of [sheet] its five tones: one hue, taken from its
  /// middle, drawn toward the background's colours by how far away it is.
  void _mix(_Sheet sheet, int from, {required int shimmer}) {
    final corners = sheet.corners;
    final seed = shimmer == 0 ? 3 : 5;
    final reach = max(2, (_pitch / 3).round());
    for (var t = 0; t < sheet.triangles; t++) {
      final a = corners[t * 3], b = corners[t * 3 + 1], c = corners[t * 3 + 2];
      final x = ((sheet.x[a] + sheet.x[b] + sheet.x[c]) / 6).floor().clamp(
        0,
        _w - 1,
      );
      final y = ((sheet.y[a] + sheet.y[b] + sheet.y[c]) / 6).floor().clamp(
        0,
        _h - 1,
      );
      final i = y * _w + x;
      final west = max(0, x - reach), east = min(_w - 1, x + reach);
      final north = max(0, y - reach), south = min(_h - 1, y + reach);
      final left = y * _w + west, right = y * _w + east;
      final up = north * _w + x, down = south * _w + x;
      final r = (_r[i] * 4 + _r[left] + _r[right] + _r[up] + _r[down]) >> 3;
      final g = (_g[i] * 4 + _g[left] + _g[right] + _g[up] + _g[down]) >> 3;
      final blue = (_b[i] * 4 + _b[left] + _b[right] + _b[up] + _b[down]) >> 3;
      final kind = _hue[(r >> 3) << 10 | (g >> 3) << 5 | (blue >> 3)];
      final away = _layered ? _far[i] : 0;
      // Large pieces differ a little, like separate strokes.
      final gain = 256 + ((_random(seed, t) - 0.5) * shimmer).round();
      for (var tone = 0; tone < 5; tone++) {
        var colour = _front[kind * 5 + tone];
        if (away > 0) {
          colour = _blend(colour, _back[kind * 5 + tone], away + (away >> 7));
        }
        final cr = min(255, (((colour >> 16) & 0xFF) * gain) >> 8);
        final cg = min(255, (((colour >> 8) & 0xFF) * gain) >> 8);
        final cb = min(255, ((colour & 0xFF) * gain) >> 8);
        // Stored the way the pixels are: red lowest.
        _colours[(from + t) * 5 + tone] = cr | cg << 8 | cb << 16;
      }
    }
  }

  /// The subject's outline, traced and straightened like every other shape.
  void _cut() {
    if (!_layered) return;
    _outlines.trace(_stands, 128, slack: 1.5 * _scale, least: 40 * _scale);
    _outlines.fill(_subject, width, height);
    for (var i = 0; i < _subject.length; i++) {
      _subject[i] = _subject[i] > 127 ? 1 : 0;
    }
  }

  /// The darkest tone everywhere, then each lighter one laid over it.
  void _layTones() {
    final smallCount = _fine.triangles;
    var o = 0;
    for (var y = 0; y < height; y++) {
      final half = (y >> 1) * _w;
      for (var x = 0; x < width; x++, o++) {
        final large =
            _layered && _subject[o] == 0 && _far[half + (x >> 1)] > 120;
        final piece = large ? smallCount + _coarse.which[o] : _fine.which[o];
        _piece[o] = piece * 5;
        _flat[o] = _colours[piece * 5];
        _toned[o] = 0;
      }
    }

    final slack = (0.7 + settings.shapes * 3) * _scale;
    for (var tone = 1; tone < 5; tone++) {
      _outlines.trace(
        _tone,
        tone,
        slack: slack,
        least: 16 * _scale * _scale,
        rough: _layered ? _far : null,
        coarsen: 1.5,
      );
      _outlines.fill(_cover, width, height);
      for (var i = 0; i < _cover.length; i++) {
        final cover = _cover[i];
        if (cover == 0) continue;
        final colour = _colours[_piece[i] + tone];
        _flat[i] = cover >= 250 ? colour : _blend(_flat[i], colour, cover);
        if (cover > 127) _toned[i] = tone;
      }
    }
  }

  /// Halftone, hatching, light beams, cut-outs, rim light and ink.
  void _decorate(int tick) {
    final coarse = _coarse, blocks = _blocks;
    final screen = _screen;
    final palette = settings.palette;
    final layered = _layered;
    final w = _w;

    // Where each tone ends and the next begins.
    const edge = [58, 104, 158, 212];
    final band = (settings.dots * 34).round();
    final pitch = max(4, (7 * _scale).round());
    final thin = max(1, pitch ~/ 4);
    final hatch = (settings.ink * 100).round();
    final accent = _stored(palette.right);
    final inked = (settings.ink * 1.5 * 256).round().clamp(0, 256);
    final rim = layered ? settings.rim : 0.0;
    final rimWide = max(2, (9 * _scale * rim).round());
    final leftLight = _stored(palette.left);
    final rightLight = _stored(palette.right);
    final web = settings.sketch * 0.16;

    // How wide each large piece's rim light is, and whether it is pencilled.
    final wide = Int32List(coarse.triangles);
    final drawn = Uint8List(coarse.triangles);
    for (var t = 0; t < coarse.triangles; t++) {
      wide[t] = rim <= 0 ? 0 : max(1, (rimWide * (0.3 + _random(21, t))).round());
      drawn[t] = _random(23, t) < web ? 1 : 0;
    }

    // The cut-out each block throws from behind the subject.
    final count = blocks.triangles;
    final shiftX = Int32List(count), shiftY = Int32List(count);
    final paper = Int32List(count);
    final cutouts = layered ? settings.cutouts : 0.0;
    const ways = [(-1.0, -0.3), (1.0, 0.25), (-0.55, 0.85), (0.8, -0.75)];
    // The cut-outs are rearranged a few times a second.
    final turn = tick ~/ 8;
    for (var t = 0; t < count; t++) {
      if (cutouts <= 0 || _random(turn, 500 + t) < 0.3) continue;
      final (dx, dy) = ways[(_random(29, t) * 4).floor()];
      final long = (18 + 46 * _random(turn, 900 + t)) * _scale * cutouts;
      shiftX[t] = (dx * long).round();
      shiftY[t] = (dy * long).round();
      paper[t] = _stored(
        palette.pieces[(_random(31, t) * palette.pieces.length).floor()],
      );
    }

    var o = 0;
    for (var y = 0; y < height; y++) {
      // The half-size rows either side of this one, weighted 3 to 1.
      final near = (y >> 1) * w;
      final next = min(_h - 1, max(0, (y >> 1) + (y.isEven ? -1 : 1))) * w;
      // Beams lean across the upper frame.
      final lean = (y * 0.55).round();
      final high = y < height * 0.72;
      for (var x = 0; x < width; x++, o++) {
        final hx = x >> 1;
        final subject = layered && _subject[o] != 0;
        final far = layered && !subject ? _far[near + hx] : 0;
        final tone = _toned[o];
        var colour = _flat[o];

        // Halftone: dots of the next tone swell toward where it begins.
        if (tone < 4 && band > 0) {
          final into = _light[near + hx] - (edge[tone] - band);
          if (into > 0 && screen[o] < into * 130 ~/ band) {
            colour = _colours[_piece[o] + tone + 1];
          }
        }

        if (tone == 0 && hatch > 0 && (x + y) % pitch < thin) {
          colour = _blend(colour, accent, hatch);
        }

        if (far > 0 && high) {
          final across = ((x - lean) << 10) ~/ width;
          if (across > 560 && across < 640 ||
              across > 668 && across < 694 ||
              across > 60 && across < 92) {
            colour = _blend(colour, 0xFFFFFF, (far * 62) >> 8);
          }
        }

        final big = coarse.which[o];
        if (far > 0 && drawn[big] != 0) {
          // A few large pieces have their edges pencilled in.
          final a = coarse.first[o], b = coarse.second[o];
          if (min(a, min(b, 255 - a - b)) < 4) {
            colour = _blend(colour, 0xFFFFFF, 80);
          }
        }

        var covered = false;
        final block = blocks.which[o];
        if (!subject && paper[block] != 0) {
          final fromX = x - shiftX[block], fromY = y - shiftY[block];
          if (fromX >= 0 &&
              fromX < width &&
              fromY >= 0 &&
              fromY < height &&
              _subject[fromY * width + fromX] != 0) {
            colour = paper[block];
            covered = true;
            // The wedges pass behind the cut-outs.
            _toned[o] = 5;
            // Printed, not painted: a screen of darker dots across it.
            if (screen[o] < 70) colour = _blend(colour, 0x200820, 70);
          }
        }

        var lit = false;
        if (subject && rim > 0) {
          final d = wide[big];
          if (x >= d && _subject[o - d] == 0) {
            colour = _blend(colour, leftLight, 240);
            lit = true;
          } else if (x + d < width && _subject[o + d] == 0) {
            colour = _blend(colour, rightLight, 240);
            lit = true;
          }
        }

        if (!covered && !lit && inked > 0) {
          final side = min(w - 1, max(0, hx + (x.isEven ? -1 : 1)));
          final i = near + hx, j = near + side, k = next + hx, l = next + side;
          var line =
              (9 * _edges[i] + 3 * (_edges[j] + _edges[k]) + _edges[l]) >> 4;
          if (line > 0) {
            line = (line * inked) >> 8;
            // Lines thin out with distance.
            line = (line * (560 - far)) ~/ 560;
            colour = _blend(colour, 0x22060C, line);
          }
        }

        _flat[o] = colour;
      }
    }
  }

  /// Long angled wedges of colour fanning out from behind the subject.
  void _wedges(int tick) {
    final amount = settings.cutouts;
    if (amount <= 0) return;
    var count = 0, sumX = 0, sumY = 0;
    for (var y = 0; y < height; y += 4) {
      for (var x = 0; x < width; x += 4) {
        if (_subject[y * width + x] == 0) continue;
        count++;
        sumX += x;
        sumY += y;
      }
    }
    final whole = (width / 4) * (height / 4);
    // With nothing in front, or nothing but, there is nowhere to put them.
    if (count < whole * 0.015 || count > whole * 0.65) return;
    final cx = sumX / count, cy = sumY / count;
    final size = sqrt(count * 16 / pi);
    final colours = settings.palette.pieces;
    final turn = tick ~/ 8;
    const number = 7;
    for (var n = 0; n < number; n++) {
      final angle =
          (n + _random(61, n) * 0.7) * 2 * pi / number +
          (_random(turn, 7000 + n) - 0.5) * 0.09;
      final half = 0.035 + 0.11 * _random(63, n);
      final long = size * (1.7 + 1.8 * _random(65, n));
      _triangle(
        cx,
        cy,
        cx + cos(angle - half) * long,
        cy + sin(angle - half) * long,
        cx + cos(angle + half) * long * 0.86,
        cy + sin(angle + half) * long * 0.86,
        _stored(colours[n % colours.length]),
        (amount * (n.isEven ? 230 : 130)).round(),
      );
    }
  }

  /// Tints the background inside a triangle.
  void _triangle(
    double ax,
    double ay,
    double bx,
    double by,
    double cx,
    double cy,
    int colour,
    int part,
  ) {
    final top = max(0, min(ay, min(by, cy)).ceil());
    final bottom = min(height - 1, max(ay, max(by, cy)).floor());
    for (var y = top; y <= bottom; y++) {
      var from = double.infinity, to = double.negativeInfinity;
      void cross(double x0, double y0, double x1, double y1) {
        if ((y - y0) * (y - y1) > 0 || y0 == y1) return;
        final x = x0 + (x1 - x0) * (y - y0) / (y1 - y0);
        if (x < from) from = x;
        if (x > to) to = x;
      }

      cross(ax, ay, bx, by);
      cross(bx, by, cx, cy);
      cross(cx, cy, ax, ay);
      final last = min(width - 1, to.isFinite ? to.floor() : -1);
      for (var x = max(0, from.isFinite ? from.ceil() : 0); x <= last; x++) {
        final o = y * width + x;
        if (_subject[o] != 0 || _toned[o] == 5) continue;
        // Flat colour with a screen of darker dots, as printed.
        _flat[o] = _blend(
          _flat[o],
          _screen[o] < 62 ? _blend(colour, 0x200820, 90) : colour,
          part,
        );
      }
    }
  }

  /// Loose pen strokes beside the subject's outline, redrawn every other frame.
  void _strokes(int tick) {
    final amount = settings.sketch;
    if (amount <= 0) return;
    final sheet = _fine;
    final r = max(3, _pitch.round());
    bool inside(int x, int y) =>
        _subject[y.clamp(0, height - 1) * width + x.clamp(0, width - 1)] != 0;
    final colours = [
      0xF4F4F4,
      _stored(settings.palette.left),
      _stored(settings.palette.right),
    ];
    final turn = tick ~/ 2;
    final thick = max(1, (1.6 * _scale).round());

    for (var v = 0; v < sheet.vertices; v++) {
      if (_random(turn ~/ 3, 4000 + v) >= amount * 0.11) continue;
      final x = sheet.x[v].round(), y = sheet.y[v].round();
      final right = inside(x + r, y) ? 1 : 0, left = inside(x - r, y) ? 1 : 0;
      final below = inside(x, y + r) ? 1 : 0, above = inside(x, y - r) ? 1 : 0;
      final count = right + left + below + above;
      if (count == 0 || count == 4) continue;
      var outX = (left - right).toDouble(), outY = (above - below).toDouble();
      final size = sqrt(outX * outX + outY * outY);
      if (size == 0) continue;
      outX /= size;
      outY /= size;
      // Along the outline, a little off it, never quite parallel.
      final gap = (4 + 13 * _random(turn, v)) * _scale;
      final long = (45 + 90 * _random(7, v)) * _scale;
      final tilt = (_random(turn, 8000 + v) - 0.5) * 0.5;
      final alongX = -outY + outX * tilt, alongY = outX + outY * tilt;
      final startX = x + outX * gap - alongX * long / 2;
      final startY = y + outY * gap - alongY * long / 2;
      final colour = colours[(_random(9, v) * 3).floor()];

      final steps = long.round();
      for (var s = 0; s <= steps; s++) {
        final px = (startX + alongX * s).round();
        final py = (startY + alongY * s).round();
        // Tapered at both ends, as a quick pen leaves it.
        final wide = s < steps * 0.2 || s > steps * 0.8 ? 1 : thick + 1;
        for (var j = 0; j < wide; j++) {
          for (var i = 0; i < wide; i++) {
            final qx = px + i, qy = py + j;
            if (qx < 0 || qy < 0 || qx >= width || qy >= height) continue;
            _flat[qy * width + qx] = colour;
          }
        }
      }
    }
  }

  /// Prints the colour layers apart, which stands in for blur on whatever is far
  /// away, and tears a few bands when a glitch is due.
  Uint8List _print(int tick) {
    final out = Uint8List(width * height * 4);
    final pixels = Uint32List.view(out.buffer);
    final apart = settings.shift * 9 * _scale;
    final layered = _layered;
    // Without depth the layers part toward the sides of the frame.
    final sides = Int32List(width);
    for (var x = 0; x < width; x++) {
      final from = (2 * x / width - 1).abs();
      sides[x] = (apart * (0.2 + 0.8 * from * from)).round();
    }
    final distance = Int32List(256);
    for (var far = 0; far < 256; far++) {
      distance[far] = (apart * (0.2 + 0.8 * far / 255)).round();
    }

    final slide = Int32List(height);
    final torn = Uint8List(height);
    final burst = tick ~/ 3;
    if (settings.glitch > 0 && _random(burst, 1) < settings.glitch * 0.28) {
      final bands = 2 + (_random(burst, 2) * 4).floor();
      for (var n = 0; n < bands; n++) {
        final top = (_random(burst, 10 + n) * height).floor();
        final tall = 2 + (_random(burst, 30 + n) * height * 0.07).floor();
        final move = ((_random(burst, 50 + n) - 0.5) * width * 0.09).round();
        for (var y = top; y < min(height, top + tall); y++) {
          slide[y] = move;
          torn[y] = 1;
        }
      }
    }

    final last = width - 1;
    for (var y = 0; y < height; y++) {
      final row = y * width;
      final half = (y >> 1) * _w;
      final move = slide[y];
      final tear = torn[y] == 0 ? 0 : (apart * 2.5).round() + 2;
      for (var x = 0; x < width; x++) {
        var at = x - move;
        at = at < 0 ? 0 : (at > last ? last : at);
        final split =
            tear +
            (!layered
                ? sides[x]
                : _subject[row + at] != 0
                ? 0
                : distance[_far[half + (at >> 1)]]);
        var red = at - split;
        var blue = at + split;
        if (red < 0) red = 0;
        if (blue > last) blue = last;
        pixels[row + x] =
            0xFF000000 |
            (_flat[row + red] & 0x0000FF) |
            (_flat[row + at] & 0x00FF00) |
            (_flat[row + blue] & 0xFF0000);
      }
    }
    return out;
  }

  /// Which kind of colour each of 32 levels a channel is: 0 for greys, then
  /// twelve hues, vivid and muted.
  Uint8List _buildHues() {
    final kinds = Uint8List(32 * 32 * 32);
    for (var i = 0; i < kinds.length; i++) {
      final r = (i >> 10) / 31, g = ((i >> 5) & 31) / 31, b = (i & 31) / 31;
      final most = max(r, max(g, b)), least = min(r, min(g, b));
      final spread = most - least;
      final saturation = most == 0 ? 0.0 : spread / most;
      if (saturation < 0.2 || spread < 0.1) continue;
      var hue = most == r
          ? ((g - b) / spread) % 6
          : most == g
          ? (b - r) / spread + 2
          : (r - g) / spread + 4;
      final step = (hue * 2 + 0.5).floor() % 12;
      kinds[i] = (saturation > 0.46 ? 1 : 13) + step;
    }
    return kinds;
  }

  /// Five tones for each kind of colour. Shadows turn toward blue and violet
  /// and lights toward yellow, as a colourist would paint them, and are then
  /// drawn toward the palette.
  Uint32List _buildRamps({required bool behind}) {
    final palette = settings.palette;
    final strength = (settings.colour * palette.take).clamp(0.0, 1.0);
    final ramps = Uint32List(25 * 5);
    const value = [0.17, 0.40, 0.70, 0.93, 1.0];
    const vivid = [0.88, 0.92, 0.86, 0.66, 0.22];
    const muted = [0.66, 0.58, 0.46, 0.32, 0.10];
    // How far each tone's hue leans, and toward what.
    const lean = [0.62, 0.32, 0.0, 0.2, 0.5];
    const toward = [252.0, 275.0, 0.0, 42.0, 48.0];
    const grey = [
      (248.0, 0.55, 0.15),
      (246.0, 0.46, 0.40),
      (248.0, 0.24, 0.68),
      (330.0, 0.09, 0.90),
      (46.0, 0.12, 1.0),
    ];
    for (var kind = 0; kind < 25; kind++) {
      // Strong reds stay red: they carry the eye.
      final red = kind == 1;
      var take = behind ? min(1.0, strength + 0.1) : strength;
      if (red && !behind) take *= 0.35;
      for (var tone = 0; tone < 5; tone++) {
        final int own;
        if (kind == 0) {
          final (h, s, v) = grey[tone];
          own = _fromHsv(h, s, v);
        } else {
          final hue = ((kind - 1) % 12) * 30.0;
          var turn = (toward[tone] - hue) % 360;
          if (turn > 180) turn -= 360;
          own = _fromHsv(
            (hue + turn * lean[tone]) % 360,
            (kind <= 12 ? vivid : muted)[tone],
            value[tone],
          );
        }
        final set = behind ? palette.far : palette.steps;
        ramps[kind * 5 + tone] = _blend(
          own,
          set[tone] & 0xFFFFFF,
          (take * 256).round(),
        );
      }
    }
    return ramps;
  }

  /// For every pixel, how far it is from the middle of its print dot (0..255),
  /// on a grid turned by 45 degrees.
  Uint8List _buildScreen() {
    final pitch = max(4.0, 8 * _scale);
    final screen = Uint8List(width * height);
    var o = 0;
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++, o++) {
        final u = (x + y) * 0.70710678 / pitch;
        final v = (x - y) * 0.70710678 / pitch;
        final du = u - u.floorToDouble() - 0.5;
        final dv = v - v.floorToDouble() - 0.5;
        screen[o] = min(255, (sqrt(du * du + dv * dv) * 360).round());
      }
    }
    return screen;
  }
}

/// [from] moved [part]/256 of the way to [to], both packed colours.
int _blend(int from, int to, int part) {
  final keep = 256 - part;
  final ends = ((from & 0xFF00FF) * keep + (to & 0xFF00FF) * part) >> 8;
  final middle = ((from & 0x00FF00) * keep + (to & 0x00FF00) * part) >> 8;
  return (ends & 0xFF00FF) | (middle & 0x00FF00);
}

/// An ARGB colour the way the pixels are stored: red lowest.
int _stored(int argb) =>
    ((argb >> 16) & 0xFF) | (argb & 0x00FF00) | (argb & 0xFF) << 16;

int _fromHsv(double hue, double saturation, double value) {
  double channel(double n) {
    final k = (n + hue / 60) % 6;
    return value - value * saturation * max(0.0, min(k, min(4 - k, 1.0)));
  }

  return (channel(5) * 255).round() << 16 |
      (channel(3) * 255).round() << 8 |
      (channel(1) * 255).round();
}

/// 0 below 0, 1 above 1 and a smooth step between.
double _ease(double x) {
  final t = x.clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}

/// A repeatable random number from 0 to 1, so every run draws the same.
double _random(int seed, int salt) {
  var x = (seed * 73856093) ^ (salt * 19349663) ^ 0x5bd1e995;
  x = (x ^ (x >> 13)) * 0x2545F491;
  return ((x ^ (x >> 16)) & 0xFFFFFF) / 0x1000000;
}
