import 'dart:math';
import 'dart:typed_data';

import 'ascii_renderer.dart';
import 'depth.dart';
import 'look.dart';

/// The colour grades of the console look: what black, middle grey and white
/// turn into, how strong colour is and how bright the middle sits.
enum RetroLook {
  noon(
    'NOON',
    [0xFF17120D, 0xFF5A4632, 0xFF8E7657, 0xFF66B4BC, 0xFFE9D9B0],
    shadow: 0xFF17120D,
    mid: 0xFF8C7254,
    light: 0xFFEAD9AE,
    saturation: 1.1,
    gamma: 0.98,
  ),
  sunset(
    'SUNSET',
    [0xFF24101A, 0xFF5B2A3A, 0xFFA8562E, 0xFFE8843C, 0xFFFFC684],
    shadow: 0xFF24101A,
    mid: 0xFFA45A34,
    light: 0xFFFFC684,
    saturation: 1.05,
    gamma: 1.02,
  ),
  night(
    'NIGHT',
    [0xFF0A0C20, 0xFF1D2448, 0xFF4A4262, 0xFF9C6A48, 0xFFD8C2A2],
    shadow: 0xFF0A0C20,
    mid: 0xFF504660,
    light: 0xFFD8C0A0,
    saturation: 0.95,
    gamma: 1.2,
  ),
  washed(
    'WASHED',
    [0xFF241E12, 0xFF6E5C40, 0xFFBC9C6C, 0xFFF0DCA8, 0xFFFFF6CC],
    shadow: 0xFF241E12,
    mid: 0xFFB49868,
    light: 0xFFFFF6CC,
    saturation: 0.95,
    gamma: 0.78,
  ),
  grim(
    'GRIM',
    [0xFF121310, 0xFF35362A, 0xFF6C6A52, 0xFF9C9270, 0xFFCFC29E],
    shadow: 0xFF121310,
    mid: 0xFF6E6A50,
    light: 0xFFCFC29E,
    saturation: 0.72,
    gamma: 1.05,
  );

  const RetroLook(
    this.label,
    this.swatch, {
    required this.shadow,
    required this.mid,
    required this.light,
    required this.saturation,
    required this.gamma,
  });

  final String label;

  /// Colours that show what the grade is like.
  final List<int> swatch;
  final int shadow;
  final int mid;
  final int light;
  final double saturation;
  final double gamma;
}

/// Every choice about the console look. The amounts run from 0 to 1.
class RetroSettings implements LookSettings {
  const RetroSettings({
    this.look = RetroLook.noon,
    this.pixels = 0.35,
    this.flat = 0.6,
    this.poly = 0.7,
    this.colour = 0.85,
    this.dither = 0,
    this.glow = 0.15,
    this.soft = 0.55,
    this.scanlines = 0,
  });

  final RetroLook look;

  /// How chunky the picture is.
  final double pixels;

  /// Surfaces smoothed into the plain shading of low-polygon models.
  final double flat;

  /// Shading broken into the facets of a low-polygon model.
  final double poly;
  final double colour;

  /// Fewer colours, hidden by a dot pattern, as 16-bit screens did.
  final double dither;
  final double glow;

  /// From hard square pixels to a soft television picture.
  final double soft;
  final double scanlines;

  @override
  bool get lettersInside => true;

  @override
  bool get usesDepth => false;

  @override
  double swayAt(double beat) => 0;

  @override
  RetroPainter painter(int width, int height) => RetroPainter(this, width, height);

  RetroSettings copyWith({
    RetroLook? look,
    double? pixels,
    double? flat,
    double? poly,
    double? colour,
    double? dither,
    double? glow,
    double? soft,
    double? scanlines,
  }) => RetroSettings(
    look: look ?? this.look,
    pixels: pixels ?? this.pixels,
    flat: flat ?? this.flat,
    poly: poly ?? this.poly,
    colour: colour ?? this.colour,
    dither: dither ?? this.dither,
    glow: glow ?? this.glow,
    soft: soft ?? this.soft,
    scanlines: scanlines ?? this.scanlines,
  );

  Map<String, dynamic> toJson() => {
    'look': look.name,
    'pixels': pixels,
    'flat': flat,
    'poly': poly,
    'colour': colour,
    'dither': dither,
    'glow': glow,
    'soft': soft,
    'scanlines': scanlines,
  };

  factory RetroSettings.fromJson(Map<String, dynamic> j) {
    double amount(String key) => (j[key] as num).toDouble();
    return RetroSettings(
      look: RetroLook.values.byName(j['look'] as String),
      pixels: amount('pixels'),
      flat: amount('flat'),
      // Projects saved before there was a polygon control have none.
      poly: j['poly'] == null ? const RetroSettings().poly : amount('poly'),
      colour: amount('colour'),
      dither: amount('dither'),
      glow: amount('glow'),
      soft: amount('soft'),
      scanlines: amount('scanlines'),
    );
  }
}

const _bayer = [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5];

/// Repaints pictures the way an early 3D console would have shown them: drawn
/// small, shaded plainly and in facets, graded, bloomed and blown back up.
class RetroPainter implements Painter {
  RetroPainter(this.settings, this.width, this.height)
    : assert(width > 1 && height > 1);

  @override
  final RetroSettings settings;
  @override
  final int width;
  @override
  final int height;

  /// The short side of the small picture. It does not grow with the export, so
  /// a 1080p file is as chunky as the preview.
  late final int _short = max(
    2,
    min(480 - (settings.pixels * 320).round(), min(width, height) * 3 ~/ 4),
  );
  late final int _w = width <= height
      ? _short
      : max(2, (width * _short / height).round());
  late final int _h = width <= height
      ? max(2, (height * _short / width).round())
      : _short;

  late final _r = Uint8List(_w * _h);
  late final _g = Uint8List(_w * _h);
  late final _b = Uint8List(_w * _h);
  late final _y = Uint8List(_w * _h);
  late final _sr = Uint8List(_w * _h);
  late final _sg = Uint8List(_w * _h);
  late final _sb = Uint8List(_w * _h);
  late final _small = Uint32List(_w * _h);

  /// The side of a facet, and the corners of the mesh they make.
  late final int _cell = max(5, _short ~/ 40);
  late final int _across = (_w - 2) ~/ _cell + 2;
  late final int _downward = (_h - 2) ~/ _cell + 2;
  late final _cornerX = Int32List(_across * _downward);
  late final _cornerY = Int32List(_across * _downward);
  late final _haloR = Uint8List(((_w + 1) >> 1) * ((_h + 1) >> 1));
  late final _haloG = Uint8List(((_w + 1) >> 1) * ((_h + 1) >> 1));
  late final _haloB = Uint8List(((_w + 1) >> 1) * ((_h + 1) >> 1));
  late final Uint32List _colours = _buildColours();
  late final Uint8List _levels = _buildLevels();
  late final Uint16List _steps = _buildSteps();

  @override
  RawFrame paint(RawFrame picture, int tick, [DepthMap? depth]) {
    assert(picture.width == width && picture.height == height);
    _shrink(picture.rgba);
    _flatten();
    _facet();
    _step();
    _grade();
    _bloom();
    _reduce();
    return RawFrame(_enlarge(), width, height);
  }

  /// Area average, down to the small picture.
  void _shrink(Uint8List src) {
    final columns = Int32List(width);
    for (var x = 0; x < width; x++) {
      columns[x] = x * _w ~/ width;
    }
    final sums = Int32List(_w * 4);
    var row = 0;
    void finish() {
      for (var x = 0; x < _w; x++) {
        final n = sums[x * 4 + 3];
        final i = row * _w + x;
        _r[i] = sums[x * 4] ~/ n;
        _g[i] = sums[x * 4 + 1] ~/ n;
        _b[i] = sums[x * 4 + 2] ~/ n;
      }
      sums.fillRange(0, sums.length, 0);
    }

    var p = 0;
    for (var y = 0; y < height; y++) {
      final into = y * _h ~/ height;
      if (into != row) {
        finish();
        row = into;
      }
      for (var x = 0; x < width; x++, p += 4) {
        final at = columns[x] * 4;
        sums[at] += src[p];
        sums[at + 1] += src[p + 1];
        sums[at + 2] += src[p + 2];
        sums[at + 3]++;
      }
    }
    finish();
  }

  /// Averages each pixel with its alike neighbours, across and then down, so
  /// surfaces go plain and outlines stay; then sharpens what is left.
  void _flatten() {
    final w = _w, h = _h;
    final flat = settings.flat;
    final radius = flat <= 0 ? 0 : (flat * 3.4).ceil();
    final alike = (6 + flat * 24).round();
    _lights(_r, _g, _b);
    // A second pass only near the top: it takes small features with it.
    for (var pass = 0; radius > 0 && pass < (flat > 0.8 ? 2 : 1); pass++) {
      for (var y = 0; y < h; y++) {
        _smoothLine(y * w, 1, w, radius, alike, _r, _g, _b, _sr, _sg, _sb);
      }
      _lights(_sr, _sg, _sb);
      for (var x = 0; x < w; x++) {
        _smoothLine(x, w, h, radius, alike, _sr, _sg, _sb, _r, _g, _b);
      }
      _lights(_r, _g, _b);
    }
    _sr.setAll(0, _r);
    _sg.setAll(0, _g);
    _sb.setAll(0, _b);
    for (var y = 0; y < h; y++) {
      final up = max(0, y - 1) * w, down = min(h - 1, y + 1) * w;
      final here = y * w;
      for (var x = 0; x < w; x++) {
        final i = here + x;
        final left = x == 0 ? i : i - 1;
        final right = x == w - 1 ? i : i + 1;
        final around = _y[up + x] + _y[down + x] + _y[left] + _y[right];
        final edge = (_y[i] * 4 - around) * 3 >> 4;
        final r = _sr[i] + edge, g = _sg[i] + edge, b = _sb[i] + edge;
        _r[i] = r < 0 ? 0 : (r > 255 ? 255 : r);
        _g[i] = g < 0 ? 0 : (g > 255 ? 255 : g);
        _b[i] = b < 0 ? 0 : (b > 255 ? 255 : b);
      }
    }
  }

  void _lights(Uint8List r, Uint8List g, Uint8List b) {
    final y = _y;
    for (var i = 0; i < y.length; i++) {
      y[i] = (54 * r[i] + 183 * g[i] + 19 * b[i]) >> 8;
    }
  }

  /// One row or column: [length] pixels, [step] apart, from [start].
  void _smoothLine(
    int start,
    int step,
    int length,
    int radius,
    int alike,
    Uint8List r,
    Uint8List g,
    Uint8List b,
    Uint8List toR,
    Uint8List toG,
    Uint8List toB,
  ) {
    for (var k = 0; k < length; k++) {
      final i = start + k * step;
      final red = r[i], green = g[i], blue = b[i];
      final from = k < radius ? start : i - radius * step;
      final to = k + radius >= length
          ? start + (length - 1) * step
          : i + radius * step;
      var sumR = 0, sumG = 0, sumB = 0, n = 0;
      for (var j = from; j <= to; j += step) {
        final dr = r[j] - red;
        if (dr > alike || dr < -alike) continue;
        final dg = g[j] - green;
        if (dg > alike || dg < -alike) continue;
        final db = b[j] - blue;
        if (db > alike || db < -alike) continue;
        sumR += r[j];
        sumG += g[j];
        sumB += b[j];
        n++;
      }
      toR[i] = sumR ~/ n;
      toG[i] = sumG ~/ n;
      toB[i] = sumB ~/ n;
    }
  }

  /// Lays a mesh of triangles over the picture, its corners pulled onto
  /// nearby outlines, and shades each one toward a single colour.
  void _facet() {
    final poly = settings.poly;
    if (poly <= 0) return;
    final w = _w, h = _h, cell = _cell, across = _across;
    _lights(_r, _g, _b);
    final reach = cell ~/ 3;
    for (var j = 0; j < _downward; j++) {
      for (var i = 0; i < across; i++) {
        final x = min(i * cell, w - 1), y = min(j * cell, h - 1);
        var bestX = x, bestY = y;
        // Corners on the border stay there, so no gap opens.
        final held = x == 0 || y == 0 || x == w - 1 || y == h - 1;
        if (!held) {
          // A fixed scatter where there is nothing to hold on to.
          final scatter = (i * 73 + j * 151) % 97;
          bestX = x + scatter % (reach * 2 + 1) - reach;
          bestY = y + (scatter >> 3) % (reach * 2 + 1) - reach;
          var best = 28;
          for (var v = y - reach; v <= y + reach; v++) {
            if (v < 1 || v >= h - 1) continue;
            for (var u = x - reach; u <= x + reach; u++) {
              if (u < 1 || u >= w - 1) continue;
              final at = v * w + u;
              final slope =
                  (_y[at + 1] - _y[at - 1]).abs() +
                  (_y[at + w] - _y[at - w]).abs();
              if (slope > best) {
                best = slope;
                bestX = u;
                bestY = v;
              }
            }
          }
        }
        final c = j * across + i;
        _cornerX[c] = bestX.clamp(0, w - 1);
        _cornerY[c] = bestY.clamp(0, h - 1);
      }
    }

    _sr.setAll(0, _r);
    _sg.setAll(0, _g);
    _sb.setAll(0, _b);
    final share = (poly.clamp(0.0, 1.0) * 256).round();
    for (var j = 0; j < _downward - 1; j++) {
      for (var i = 0; i < across - 1; i++) {
        final a = j * across + i, b = a + 1, c = a + across, d = c + 1;
        // The diagonal turns from square to square.
        if ((i + j).isEven) {
          _triangle(a, b, d, share);
          _triangle(a, d, c, share);
        } else {
          _triangle(a, b, c, share);
          _triangle(b, d, c, share);
        }
      }
    }
  }

  /// Moves the pixels inside three corners [share] (of 256) of the way to their
  /// average. A triangle with much going on in it (an eye, a mouth, lettering)
  /// is left mostly alone, as is any pixel unlike the average, so only plain
  /// surfaces turn into facets.
  void _triangle(int a, int b, int c, int share) {
    final x0 = _cornerX[a], y0 = _cornerY[a];
    var x1 = _cornerX[b], y1 = _cornerY[b];
    var x2 = _cornerX[c], y2 = _cornerY[c];
    final turn = (x1 - x0) * (y2 - y0) - (y1 - y0) * (x2 - x0);
    if (turn == 0) return;
    if (turn < 0) {
      (x1, x2) = (x2, x1);
      (y1, y2) = (y2, y1);
    }
    final left = min(x0, min(x1, x2)), right = max(x0, max(x1, x2));
    final top = min(y0, min(y1, y2)), bottom = max(y0, max(y1, y2));
    var sumR = 0, sumG = 0, sumB = 0, n = 0;
    var darkest = 255, brightest = 0;
    void visit(void Function(int at) use) {
      for (var y = top; y <= bottom; y++) {
        for (var x = left; x <= right; x++) {
          if ((x1 - x0) * (y - y0) - (y1 - y0) * (x - x0) < 0) continue;
          if ((x2 - x1) * (y - y1) - (y2 - y1) * (x - x1) < 0) continue;
          if ((x0 - x2) * (y - y2) - (y0 - y2) * (x - x2) < 0) continue;
          use(y * _w + x);
        }
      }
    }

    visit((at) {
      sumR += _sr[at];
      sumG += _sg[at];
      sumB += _sb[at];
      n++;
      final light = _y[at];
      if (light < darkest) darkest = light;
      if (light > brightest) brightest = light;
    });
    if (n == 0) return;
    final busy = brightest - darkest;
    if (busy >= 56) return;
    final plain = busy <= 24 ? share : share * (56 - busy) ~/ 32;
    final r = sumR ~/ n, g = sumG ~/ n, bl = sumB ~/ n;
    // Each face is lit at one of a few levels, so that neighbouring faces show
    // as separate planes.
    final lit = (54 * r + 183 * g + 19 * bl) >> 8;
    final level = (lit + 8) & ~15;
    final gain = lit == 0 ? 256 : (level * 256) ~/ lit;
    final faceR = min(255, (r * gain) >> 8);
    final faceG = min(255, (g * gain) >> 8);
    final faceB = min(255, (bl * gain) >> 8);
    visit((at) {
      final apart = max(
        (_sr[at] - r).abs(),
        max((_sg[at] - g).abs(), (_sb[at] - bl).abs()),
      );
      if (apart >= 40) return;
      final part = apart <= 16 ? plain : plain * (40 - apart) ~/ 24;
      _r[at] = _sr[at] + (((faceR - _sr[at]) * part) >> 8);
      _g[at] = _sg[at] + (((faceG - _sg[at]) * part) >> 8);
      _b[at] = _sb[at] + (((faceB - _sb[at]) * part) >> 8);
    });
  }

  /// Gathers light into a few soft-edged steps, keeping each colour's hue: the
  /// broad bands of light on a simple model.
  void _step() {
    if (settings.flat <= 0) return;
    final steps = _steps;
    for (var i = 0; i < _small.length; i++) {
      final light = (54 * _r[i] + 183 * _g[i] + 19 * _b[i]) >> 8;
      final gain = steps[light];
      final r = (_r[i] * gain) >> 8;
      final g = (_g[i] * gain) >> 8;
      final b = (_b[i] * gain) >> 8;
      _r[i] = r > 255 ? 255 : r;
      _g[i] = g > 255 ? 255 : g;
      _b[i] = b > 255 ? 255 : b;
    }
  }

  /// How much to multiply a pixel by, out of 256, for each amount of light.
  Uint16List _buildSteps() {
    final strength = settings.flat.clamp(0.0, 1.0) * 0.6;
    const bands = 9;
    final table = Uint16List(256);
    for (var v = 0; v < 256; v++) {
      final at = v / 255 * bands;
      final band = at.floorToDouble();
      final part = ((at - band - 0.3) / 0.4).clamp(0.0, 1.0);
      final eased = part * part * (3 - 2 * part);
      final stepped = (band + eased) / bands * 255;
      final wanted = v + (stepped - v) * strength;
      table[v] = v == 0 ? 256 : (wanted / v * 256).round().clamp(0, 640);
    }
    return table;
  }

  void _grade() {
    final colours = _colours;
    for (var i = 0; i < _small.length; i++) {
      final c =
          colours[(_r[i] >> 3) << 10 | (_g[i] >> 3) << 5 | (_b[i] >> 3)];
      _r[i] = c >> 16;
      _g[i] = c >> 8;
      _b[i] = c;
    }
  }

  /// Bright places bleed into their surroundings. The bleed is soft anyway, so
  /// it is worked out at half size.
  void _bloom() {
    final glow = settings.glow;
    if (glow <= 0) return;
    final w = _w, h = _h;
    final hw = (w + 1) >> 1, hh = (h + 1) >> 1;
    final planes = [_haloR, _haloG, _haloB];
    for (var y = 0; y < hh; y++) {
      for (var x = 0; x < hw; x++) {
        final i = (y * 2) * w + x * 2;
        final light = (54 * _r[i] + 183 * _g[i] + 19 * _b[i]) >> 8;
        final over = light > 185 ? light - 185 : 0;
        final at = y * hw + x;
        _haloR[at] = (_r[i] * over) ~/ 95;
        _haloG[at] = (_g[i] * over) ~/ 95;
        _haloB[at] = (_b[i] * over) ~/ 95;
      }
    }
    final radius = max(1, min(hw, hh) ~/ 30);
    for (final plane in planes) {
      _blur(plane, hw, hh, radius);
      _blur(plane, hw, hh, radius);
    }
    final add = (glow * 420).round();
    for (var y = 0; y < h; y++) {
      final half = (y >> 1) * hw;
      for (var x = 0; x < w; x++) {
        final i = y * w + x, at = half + (x >> 1);
        final r = _r[i] + ((_haloR[at] * add) >> 8);
        final g = _g[i] + ((_haloG[at] * add) >> 8);
        final b = _b[i] + ((_haloB[at] * add) >> 8);
        _r[i] = r > 255 ? 255 : r;
        _g[i] = g > 255 ? 255 : g;
        _b[i] = b > 255 ? 255 : b;
      }
    }
  }

  /// A box blur in place, across then down.
  void _blur(Uint8List plane, int w, int h, int radius) {
    final span = radius * 2 + 1;
    final line = Uint8List(max(w, h));
    void pass(int start, int step, int length) {
      for (var k = 0; k < length; k++) {
        line[k] = plane[start + k * step];
      }
      final last = length - 1;
      var sum = 0;
      for (var k = -radius; k <= radius; k++) {
        sum += line[k < 0 ? 0 : (k > last ? last : k)];
      }
      for (var k = 0; k < length; k++) {
        plane[start + k * step] = sum ~/ span;
        final next = k + radius + 1, gone = k - radius;
        sum += line[next > last ? last : next] - line[gone < 0 ? 0 : gone];
      }
    }

    for (var y = 0; y < h; y++) {
      pass(y * w, 1, w);
    }
    for (var x = 0; x < w; x++) {
      pass(x, w, h);
    }
  }

  /// Down to few colours, with an ordered dot pattern to hide the steps.
  void _reduce() {
    final levels = _levels;
    final w = _w;
    for (var y = 0; y < _h; y++) {
      for (var x = 0; x < w; x++) {
        final i = y * w + x;
        final row = _bayer[(y & 3) << 2 | (x & 3)] << 8;
        _small[i] =
            levels[row | _r[i]] |
            levels[row | _g[i]] << 8 |
            levels[row | _b[i]] << 16;
      }
    }
  }

  /// Back to full size. Each boundary between two small pixels is as soft as
  /// asked: not at all gives hard squares.
  Uint8List _enlarge() {
    final soft = settings.soft;
    (Int32List, Int32List, Int32List) taps(int full, int small) {
      final first = Int32List(full);
      final second = Int32List(full);
      final share = Int32List(full);
      for (var i = 0; i < full; i++) {
        final at = (i + 0.5) * small / full - 0.5;
        final low = at.floor();
        var part = at - low;
        part = soft <= 0
            ? (part < 0.5 ? 0 : 1)
            : ((part - 0.5) / soft + 0.5).clamp(0.0, 1.0);
        first[i] = max(0, low);
        second[i] = min(small - 1, low + 1);
        share[i] = (part * 256).round();
      }
      return (first, second, share);
    }

    final (left, right, across) = taps(width, _w);
    final (above, below, down) = taps(height, _h);
    final out = Uint8List(width * height * 4);
    final pixels = Uint32List.view(out.buffer);
    final dim = 256 - (settings.scanlines * 120).round();

    final small = _small;
    var o = 0;
    for (var y = 0; y < height; y++) {
      final top = above[y] * _w;
      final bottom = below[y] * _w;
      final fall = down[y];
      // The lower part of every small row is the gap between scan lines.
      final place = (y + 0.5) * _h / height;
      final dark = dim < 256 && place - place.floorToDouble() > 0.62;
      for (var x = 0; x < width; x++, o++) {
        final a = left[x], b = right[x], share = across[x];
        // Inside a square pixel there is nothing to mix.
        var colour = share == 0 && fall == 0
            ? small[top + a]
            : _mix(
                _mix(small[top + a], small[top + b], share),
                _mix(small[bottom + a], small[bottom + b], share),
                fall,
              );
        if (dark) {
          colour =
              ((((colour & 0xFF00FF) * dim) >> 8) & 0xFF00FF) |
              ((((colour & 0x00FF00) * dim) >> 8) & 0x00FF00);
        }
        pixels[o] = 0xFF000000 | colour;
      }
    }
    return out;
  }

  /// Red and blue together, green on its own; [share] is out of 256.
  static int _mix(int a, int b, int share) {
    if (share == 0 || a == b) return a;
    if (share == 256) return b;
    final keep = 256 - share;
    final outer = ((a & 0xFF00FF) * keep + (b & 0xFF00FF) * share) >> 8;
    final middle = ((a & 0x00FF00) * keep + (b & 0x00FF00) * share) >> 8;
    return (outer & 0xFF00FF) | (middle & 0x00FF00);
  }

  /// What every colour becomes, worked out once for 32 levels a channel.
  Uint32List _buildColours() {
    final look = settings.look;
    final take = settings.colour.clamp(0.0, 1.0);
    final table = Uint32List(32 * 32 * 32);
    for (var i = 0; i < table.length; i++) {
      final from = [(i >> 10) / 31, ((i >> 5) & 31) / 31, (i & 31) / 31];
      final light = 0.21 * from[0] + 0.72 * from[1] + 0.07 * from[2];
      var packed = 0;
      for (var c = 0; c < 3; c++) {
        var v = (light + (from[c] - light) * look.saturation).clamp(0.0, 1.0);
        v = pow(v, look.gamma).toDouble();
        final shift = 16 - c * 8;
        final low = (look.shadow >> shift) & 0xFF;
        final mid = (look.mid >> shift) & 0xFF;
        final high = (look.light >> shift) & 0xFF;
        final graded = v < 0.5
            ? low + (mid - low) * v * 2
            : mid + (high - mid) * (v * 2 - 1);
        final mixed = from[c] * 255 + (graded - from[c] * 255) * take;
        packed |= mixed.round().clamp(0, 255) << shift;
      }
      table[i] = packed;
    }
    return table;
  }

  /// For each of the 16 places in the dot pattern, what each value becomes.
  Uint8List _buildLevels() {
    final bits = (8 - settings.dither * 4).round().clamp(4, 8);
    final top = (1 << bits) - 1;
    final table = Uint8List(16 * 256);
    for (var place = 0; place < 16; place++) {
      for (var v = 0; v < 256; v++) {
        final level = min(top, (v * top / 255 + (place + 0.5) / 16).floor());
        table[place << 8 | v] = (level * 255 / top).round();
      }
    }
    return table;
  }
}
