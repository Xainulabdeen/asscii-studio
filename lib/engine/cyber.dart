import 'dart:math';
import 'dart:typed_data';

import 'ascii_renderer.dart';
import 'depth.dart';
import 'look.dart';

/// The neon colour designs. Each maps shadow to light through five colours,
/// one run for cool parts of the picture and one for warm parts (skin, lamps,
/// wood), and lights outlines in two colours, one from each side.
enum CyberLook {
  neon(
    'NEON',
    cool: [0xFF070322, 0xFF1D1486, 0xFF2E52FF, 0xFF18D4FF, 0xFF9AF6FF],
    warm: [0xFF150428, 0xFF5A0E88, 0xFFC615A8, 0xFFFF48C2, 0xFFFFC2EC],
    left: 0xFF1FF4FF,
    right: 0xFFFF1FCF,
  ),
  haze(
    'HAZE',
    cool: [0xFF0E0524, 0xFF2C1158, 0xFF582894, 0xFF9A60D2, 0xFFEADAFF],
    warm: [0xFF1C0626, 0xFF55105C, 0xFFAA2088, 0xFFEE72C4, 0xFFFFE6F4],
    left: 0xFF8C78FF,
    right: 0xFFFF4AB6,
  ),
  runner(
    'RUNNER',
    cool: [0xFF06101C, 0xFF093A5A, 0xFF0B86AC, 0xFF22E8B2, 0xFFE2FFE6],
    warm: [0xFF1C0C26, 0xFF5A2252, 0xFFC83E5C, 0xFFFFAE32, 0xFFFFF6A0],
    left: 0xFF38FF86,
    right: 0xFF22C4FF,
  ),
  acid(
    'ACID',
    cool: [0xFF000000, 0xFF26002E, 0xFFF00E3A, 0xFF00F562, 0xFFFFFFFF],
    warm: [0xFF040006, 0xFF3C0018, 0xFFC0082E, 0xFFFF2450, 0xFFF4FFF8],
    left: 0xFF00FF62,
    right: 0xFFFF0C42,
  ),
  solar(
    'SOLAR',
    cool: [0xFF0A0822, 0xFF141F8E, 0xFF1C6AEA, 0xFFFF3650, 0xFFFFE800],
    warm: [0xFF16041A, 0xFF780A38, 0xFFEA123E, 0xFFFF8A1A, 0xFFFFF246],
    left: 0xFFFF1A6C,
    right: 0xFF18E8FF,
  );

  const CyberLook(
    this.label, {
    required this.cool,
    required this.warm,
    required this.left,
    required this.right,
  });

  final String label;
  final List<int> cool;
  final List<int> warm;
  final int left;
  final int right;

  /// Colours that show what the design is like.
  List<int> get swatch => [cool[1], cool[2], warm[2], warm[3], cool[4]];
}

/// Every choice about the neon look. The amounts run from 0 to 1.
class CyberSettings implements LookSettings {
  const CyberSettings({
    this.look = CyberLook.neon,
    this.colour = 0.9,
    this.shadows = 0.8,
    this.cel = 0.65,
    this.ink = 0.6,
    this.glow = 0.6,
    this.split = 0.35,
    this.glitch = 0.3,
    this.shards = 0.25,
    this.invert = 0.25,
    this.echo = 0,
    this.scanlines = 0.2,
    this.negative = false,
    this.depth = 0.75,
    this.drift = 0.5,
    this.showDepth = false,
  });

  final CyberLook look;

  /// How far the neon colours replace the footage's own.
  final double colour;

  /// Shadows held to black and the brightest lights to white, so shapes keep
  /// their depth whatever the neon colours are doing.
  final double shadows;

  /// Flat bands of colour, as drawn animation is shaded.
  final double cel;
  final double ink;

  /// Light spilling from outlines and highlights.
  final double glow;

  /// Red and blue pulled apart, most at the sides.
  final double split;
  final double glitch;

  /// Slivers of the picture held in negative.
  final double shards;

  /// How often the colours flip to their negative for an instant.
  final double invert;

  /// Coloured repeats of the outlines trailing to one side.
  final double echo;
  final double scanlines;

  /// Shadows and highlights swapped for the whole clip.
  final bool negative;

  /// How differently near and far things are painted.
  final double depth;

  /// A 2.5D sway for photos: near things slide against far ones.
  final double drift;

  /// Shows the depth itself, white near and black far.
  final bool showDepth;

  /// Lettering goes on top, so it stays sharp.
  @override
  bool get lettersInside => false;

  @override
  bool get usesDepth => depth > 0 || drift > 0 || showDepth;

  /// Out and back every 96 frames.
  @override
  double swayAt(double beat) => drift * 0.024 * sin(2 * pi * beat / 96);

  @override
  CyberPainter painter(int width, int height) =>
      CyberPainter(this, width, height);

  CyberSettings copyWith({
    CyberLook? look,
    double? colour,
    double? shadows,
    double? cel,
    double? ink,
    double? glow,
    double? split,
    double? glitch,
    double? shards,
    double? invert,
    double? echo,
    double? scanlines,
    bool? negative,
    double? depth,
    double? drift,
    bool? showDepth,
  }) => CyberSettings(
    look: look ?? this.look,
    colour: colour ?? this.colour,
    shadows: shadows ?? this.shadows,
    cel: cel ?? this.cel,
    ink: ink ?? this.ink,
    glow: glow ?? this.glow,
    split: split ?? this.split,
    glitch: glitch ?? this.glitch,
    shards: shards ?? this.shards,
    invert: invert ?? this.invert,
    echo: echo ?? this.echo,
    scanlines: scanlines ?? this.scanlines,
    negative: negative ?? this.negative,
    depth: depth ?? this.depth,
    drift: drift ?? this.drift,
    showDepth: showDepth ?? this.showDepth,
  );

  Map<String, dynamic> toJson() => {
    'look': look.name,
    'colour': colour,
    'shadows': shadows,
    'cel': cel,
    'ink': ink,
    'glow': glow,
    'split': split,
    'glitch': glitch,
    'shards': shards,
    'invert': invert,
    'echo': echo,
    'scanlines': scanlines,
    'negative': negative,
    'depth': depth,
    'drift': drift,
    'showDepth': showDepth,
  };

  factory CyberSettings.fromJson(Map<String, dynamic> j) {
    double amount(String key) => (j[key] as num).toDouble();
    return CyberSettings(
      look: CyberLook.values.byName(j['look'] as String),
      colour: amount('colour'),
      // Missing from projects saved before this control.
      shadows: (j['shadows'] as num?)?.toDouble() ?? 0.8,
      cel: amount('cel'),
      ink: amount('ink'),
      glow: amount('glow'),
      split: amount('split'),
      glitch: amount('glitch'),
      shards: amount('shards'),
      invert: amount('invert'),
      echo: amount('echo'),
      scanlines: amount('scanlines'),
      negative: j['negative'] as bool,
      depth: (j['depth'] as num?)?.toDouble() ?? 0.75,
      drift: (j['drift'] as num?)?.toDouble() ?? 0.5,
      showDepth: j['showDepth'] as bool? ?? false,
    );
  }
}

/// Repaints pictures as neon-lit drawn animation: flat bands of electric
/// colour, ink lines that turn to light in the dark, a glow around them, split
/// colour, tears and colour inversions.
class CyberPainter implements Painter {
  CyberPainter(this.settings, this.width, this.height)
    : assert(width > 1 && height > 1);

  @override
  final CyberSettings settings;
  @override
  final int width;
  @override
  final int height;

  /// Everything is drawn relative to a 720-pixel-high frame.
  late final double _scale = min(width, height) / 720;

  /// Colour and lines are found at half size, the glow at a quarter.
  late final int _w = (width + 1) >> 1;
  late final int _h = (height + 1) >> 1;
  late final int _qw = (_w + 1) >> 1;
  late final int _qh = (_h + 1) >> 1;

  late final _r = Uint8List(_w * _h);
  late final _g = Uint8List(_w * _h);
  late final _b = Uint8List(_w * _h);
  late final _y = Uint8List(_w * _h);
  late final _sr = Uint8List(_w * _h);
  late final _sg = Uint8List(_w * _h);
  late final _sb = Uint8List(_w * _h);
  late final _edges = Uint8List(_w * _h);

  /// Which of the two lights an edge catches: 0 the left, 1 the right.
  late final _side = Uint8List(_w * _h);
  late final _glowLeft = Uint8List(_qw * _qh);
  late final _glowRight = Uint8List(_qw * _qh);
  late final _flat = Uint32List(width * height);
  late final Uint32List _colours = _buildColours();
  late final Uint32List _distant = _buildColours(distant: true);

  /// How near each half-size pixel is, how much it is treated as far away, and
  /// a softened picture for the far ones.
  late final _near = Uint8List(_w * _h);
  late final _away = Uint8List(_w * _h);

  /// Nearness with its edges rounded off, so outlines run clean past hair.
  late final _round = Uint8List(_w * _h);

  /// How near the background of each half-size row is.
  late final _behind = Uint8List(_h);
  late final _br = Uint8List(_w * _h);
  late final _bg = Uint8List(_w * _h);
  late final _bb = Uint8List(_w * _h);

  /// Whether the frame being painted has depth to go by.
  var _layered = false;

  /// [tick] times the glitches and inversions.
  @override
  RawFrame paint(RawFrame picture, int tick, [DepthMap? depth]) {
    assert(picture.width == width && picture.height == height);
    _layered = depth != null && settings.usesDepth;
    if (_layered) {
      depth!.spread(_near, _w, _h);
      if (settings.showDepth) return _depthPicture(depth);
    }
    _halve(picture.rgba);
    _smooth();
    if (_layered) _recede();
    _findEdges();
    _spill();
    _colourIn();
    return RawFrame(_finish(tick), width, height);
  }

  RawFrame _depthPicture(DepthMap depth) {
    final near = Uint8List(width * height);
    depth.spread(near, width, height);
    final out = Uint8List(width * height * 4);
    final pixels = Uint32List.view(out.buffer);
    for (var i = 0; i < near.length; i++) {
      pixels[i] = 0xFF000000 | near[i] * 0x010101;
    }
    return RawFrame(out, width, height);
  }

  /// Works out which pixels are far away, and softens a copy for them.
  void _recede() {
    final amount = settings.depth;
    final weights = Uint8List.fromList([
      // Everything from 170 up is in front; 40 and below is as far as it gets.
      for (var near = 0; near < 256; near++)
        (_ease((170 - near) / 130) * amount * 255).round(),
    ]);
    for (var i = 0; i < _away.length; i++) {
      _away[i] = weights[_near[i]];
    }
    final radius = (3 * _scale).round().clamp(1, 6);
    _round.setAll(0, _near);
    _blur(_round, _w, _h, radius);
    // A fifth of the way up each row's nearness is taken as its background.
    final counts = Int32List(256);
    for (var y = 0; y < _h; y++) {
      counts.fillRange(0, 256, 0);
      for (var x = 0; x < _w; x++) {
        counts[_near[y * _w + x]]++;
      }
      var level = 0, seen = counts[0];
      while (seen <= _w ~/ 5 && level < 255) {
        seen += counts[++level];
      }
      _behind[y] = level;
    }
    for (final (from, to) in [(_r, _br), (_g, _bg), (_b, _bb)]) {
      to.setAll(0, from);
      _blur(to, _w, _h, radius);
    }
  }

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

  /// Averages each pixel with its alike neighbours, across and then down, so
  /// surfaces go flat while eyes and outlines stay.
  void _smooth() {
    final cel = settings.cel;
    if (cel > 0) {
      final radius = (cel * 4 * _scale).round().clamp(1, 6);
      final alike = (8 + cel * 26).round();
      for (var y = 0; y < _h; y++) {
        _smoothLine(y * _w, 1, _w, radius, alike, _r, _g, _b, _sr, _sg, _sb);
      }
      for (var x = 0; x < _w; x++) {
        _smoothLine(x, _w, _h, radius, alike, _sr, _sg, _sb, _r, _g, _b);
      }
    }
    for (var i = 0; i < _y.length; i++) {
      _y[i] = (54 * _r[i] + 183 * _g[i] + 19 * _b[i]) >> 8;
    }
  }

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

  void _findEdges() {
    final w = _w;
    // More ink means fainter changes get a line.
    final from = (100 + (1 - settings.ink) * 240).round();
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
        final a = across < 0 ? -across : across;
        final d = down < 0 ? -down : down;
        final strength = (a + d - from) * 2;
        _edges[i] = strength <= 0 ? 0 : (strength > 255 ? 255 : strength);
        _side[i] = (a >= d ? across : down) > 0 ? 1 : 0;
      }
    }
  }

  /// The soft light around outlines and highlights, in the two rim colours.
  void _spill() {
    if (settings.glow <= 0) return;
    final negative = settings.negative;
    for (var y = 0; y < _qh; y++) {
      for (var x = 0; x < _qw; x++) {
        var left = 0, right = 0, light = 0;
        for (var v = y * 2; v < min(_h, y * 2 + 2); v++) {
          for (var u = x * 2; u < min(_w, x * 2 + 2); u++) {
            final i = v * _w + u;
            final edge = max(0, _edges[i] - 90) * 255 ~/ 165;
            if (_side[i] == 0) {
              if (edge > left) left = edge;
            } else if (edge > right) {
              right = edge;
            }
            final here = negative ? 255 - _y[i] : _y[i];
            if (here > light) light = here;
          }
        }
        final shine = light > 228 ? (light - 228) * 3 : 0;
        final at = y * _qw + x;
        _glowLeft[at] = min(255, left + shine);
        _glowRight[at] = min(255, right + shine);
      }
    }
    final radius = (4 * _scale).round().clamp(1, 10);
    for (final plane in [_glowLeft, _glowRight]) {
      _blur(plane, _qw, _qh, radius);
      _blur(plane, _qw, _qh, radius);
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

  /// Neon colour, ink, glow, trails and scan lines, at full size.
  void _colourIn() {
    final colours = _colours;
    final w = _w;
    final look = settings.look;
    final leftR = (look.left >> 16) & 0xFF,
        leftG = (look.left >> 8) & 0xFF,
        leftB = look.left & 0xFF;
    final rightR = (look.right >> 16) & 0xFF,
        rightG = (look.right >> 8) & 0xFF,
        rightB = look.right & 0xFF;
    final glow = (settings.glow * 460).round();
    final inked = (settings.ink * 2 * 256).round().clamp(0, 256);
    final negative = settings.negative;
    final echo = (settings.echo * 230).round();
    final reach = max(2, (14 * _scale).round());
    final rim = (settings.glow * 330).round();
    final off = max(2, (4 * _scale).round());
    final scan = 256 - (settings.scanlines * 90).round();
    final pitch = max(3, (4 * _scale).round());

    final layered = _layered;
    final distant = layered ? _distant : null;
    final halo = layered ? (settings.depth * 9).round() : 0;

    var o = 0;
    for (var y = 0; y < height; y++) {
      // The half-size rows either side of this one, weighted 3 to 1.
      final hy = y >> 1;
      final near = hy * w;
      final far = min(_h - 1, max(0, hy + (y.isEven ? -1 : 1))) * w;
      final soft = (y >> 2) * _qw;
      final dim = scan < 256 && y % pitch >= (pitch + 1) >> 1;
      for (var x = 0; x < width; x++, o++) {
        final hx = x >> 1;
        final side = min(w - 1, max(0, hx + (x.isEven ? -1 : 1)));
        final i = near + hx, j = near + side, k = far + hx, l = far + side;

        var sr = (9 * _r[i] + 3 * (_r[j] + _r[k]) + _r[l]) >> 4;
        var sg = (9 * _g[i] + 3 * (_g[j] + _g[k]) + _g[l]) >> 4;
        var sb = (9 * _b[i] + 3 * (_b[j] + _b[k]) + _b[l]) >> 4;
        final away = layered ? _away[near + hx] : 0;
        if (away > 0) {
          // Far things lose their fine detail.
          sr += ((_br[i] - sr) * away) >> 8;
          sg += ((_bg[i] - sg) * away) >> 8;
          sb += ((_bb[i] - sb) * away) >> 8;
        }
        final index = (sr >> 3) << 10 | (sg >> 3) << 5 | (sb >> 3);
        final colour = colours[index];
        var r = (colour >> 16) & 0xFF;
        var g = (colour >> 8) & 0xFF;
        var b = colour & 0xFF;
        if (away > 0) {
          // And turn darker and cooler.
          final there = distant![index];
          r += ((((there >> 16) & 0xFF) - r) * away) >> 8;
          g += ((((there >> 8) & 0xFF) - g) * away) >> 8;
          b += (((there & 0xFF) - b) * away) >> 8;
        }

        var line =
            (9 * _edges[i] + 3 * (_edges[j] + _edges[k]) + _edges[l]) >> 4;
        if (line > 0) {
          line = (line * inked) >> 8;
          if (away > 0) line = (line * (340 - away)) ~/ 340;
          // The brighter side of the line: an eye in a lit face is inked, the
          // edge of dark hair against night is lit.
          var shade = 0;
          if (line > 0) {
            final up = i >= w * 3 ? i - w * 3 : i;
            final down = i + w * 3 < _y.length ? i + w * 3 : i;
            final before = hx >= 3 ? i - 3 : i;
            final after = hx + 3 < w ? i + 3 : i;
            final a = _y[up], b = _y[down], c = _y[before], d = _y[after];
            shade = negative
                ? 255 - min(min(a, b), min(c, d))
                : max(max(a, b), max(c, d));
          }
          if (shade > 74) {
            // Black ink where there is light to draw against.
            r += ((6 - r) * line) >> 8;
            g += ((2 - g) * line) >> 8;
            b += ((22 - b) * line) >> 8;
          } else {
            // In the dark the line itself is the light.
            final first = _side[i] == 0;
            r += (((first ? leftR : rightR) - r) * line) >> 8;
            g += (((first ? leftG : rightG) - g) * line) >> 8;
            b += (((first ? leftB : rightB) - b) * line) >> 8;
          }
        }

        if (glow > 0) {
          final at = soft + (x >> 2);
          final one = (_glowLeft[at] * glow) >> 8;
          final two = (_glowRight[at] * glow) >> 8;
          if (one > 0 || two > 0) {
            r += (leftR * one + rightR * two) >> 8;
            g += (leftG * one + rightG * two) >> 8;
            b += (leftB * one + rightB * two) >> 8;
          }
        }

        if (rim > 0) {
          // A crisp light beside each strong outline: one colour on its left,
          // the other on its right.
          final one = hx + off < w ? _edges[near + hx + off] - 150 : 0;
          final two = hx >= off ? _edges[near + hx - off] - 150 : 0;
          if (one > 0) {
            final much = (one * rim) >> 7;
            final part = much > 256 ? 256 : much;
            r += ((leftR - r) * part) >> 8;
            g += ((leftG - g) * part) >> 8;
            b += ((leftB - b) * part) >> 8;
          }
          if (two > 0) {
            final much = (two * rim) >> 7;
            final part = much > 256 ? 256 : much;
            r += ((rightR - r) * part) >> 8;
            g += ((rightG - g) * part) >> 8;
            b += ((rightB - b) * part) >> 8;
          }
        }

        if (halo > 0) {
          // A light around the outline of whatever stands in front: just
          // outside it, where something beside is much nearer.
          final here = _round[near + hx];
          final ahead = hx + off < w ? _round[near + hx + off] - here : 0;
          final behind = hx >= off ? _round[near + hx - off] - here : 0;
          if (ahead > 26) {
            final much = (ahead - 26) * halo;
            final part = much > 256 ? 256 : much;
            r += ((leftR - r) * part) >> 8;
            g += ((leftG - g) * part) >> 8;
            b += ((leftB - b) * part) >> 8;
          }
          if (behind > 26) {
            final much = (behind - 26) * halo;
            final part = much > 256 ? 256 : much;
            r += ((rightR - r) * part) >> 8;
            g += ((rightG - g) * part) >> 8;
            b += ((rightB - b) * part) >> 8;
          }
        }

        if (echo > 0) {
          // Three fading repeats of the outlines, trailing left.
          for (var n = 1; n <= 3; n++) {
            final from = hx + reach * n;
            if (from >= w) break;
            final edge = (_edges[near + from] * echo) >> (7 + n);
            if (edge == 0) continue;
            final first = n != 2;
            r += ((first ? leftR : rightR) * edge) >> 8;
            g += ((first ? leftG : rightG) * edge) >> 8;
            b += ((first ? leftB : rightB) * edge) >> 8;
          }
        }

        if (r > 255) r = 255;
        if (g > 255) g = 255;
        if (b > 255) b = 255;
        if (dim) {
          r = (r * scan) >> 8;
          g = (g * scan) >> 8;
          b = (b * scan) >> 8;
        }
        _flat[o] = r | g << 8 | b << 16;
      }
    }
  }

  /// Splits the colours apart, tears bands, streaks light across and, now and
  /// then, flips the picture to its negative.
  Uint8List _finish(int tick) {
    final out = Uint8List(width * height * 4);
    final pixels = Uint32List.view(out.buffer);
    final apart = settings.split * 10 * _scale;
    final offsets = Int32List(width);
    for (var x = 0; x < width; x++) {
      final from = (2 * x / width - 1).abs();
      offsets[x] = (apart * (0.2 + 0.8 * from * from)).round();
    }

    final slide = Int32List(height);
    final torn = Uint8List(height);
    final burst = tick ~/ 3;
    // Never at the very start, so the first picture shown is a clean one.
    if (burst > 0 && _random(burst, 1) < settings.glitch * 0.35) {
      final bands = 2 + (_random(burst, 2) * 5).floor();
      for (var n = 0; n < bands; n++) {
        final top = (_random(burst, 10 + n) * height).floor();
        final tall = 2 + (_random(burst, 30 + n) * height * 0.07).floor();
        final move = ((_random(burst, 50 + n) - 0.5) * width * 0.12).round();
        for (var y = top; y < min(height, top + tall); y++) {
          slide[y] = move;
          torn[y] = 1;
        }
      }
    }

    final last = width - 1;
    for (var y = 0; y < height; y++) {
      final row = y * width;
      final move = slide[y];
      final tear = torn[y] == 0 ? 0 : (apart * 2).round() + 3;
      for (var x = 0; x < width; x++) {
        var at = x - move;
        at = at < 0 ? 0 : (at > last ? last : at);
        final split = offsets[x] + tear;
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

    _shards(pixels, tick);
    _streaks(pixels, tick);
    _flip(pixels, tick);
    return out;
  }

  /// Slanted slivers held in negative and edged with light, moving a few times
  /// a second. They keep to the sides unless turned well up, so faces stay
  /// clear.
  void _shards(Uint32List pixels, int tick) {
    final amount = settings.shards;
    if (amount <= 0) return;
    final turn = tick ~/ 12;
    // A quarter of the width from top to bottom, leaning either way.
    final lean = (_random(turn, 400) < 0.5 ? -0.25 : 0.25) * width / height;
    final edge = max(1, (2.5 * _scale).round());
    final first = _stored(settings.look.left);
    final second = _stored(settings.look.right);
    final count = 1 + (amount * 4).round();
    for (var n = 0; n < count; n++) {
      // Where it crosses the middle row, as a share of the width.
      var place = _random(turn, 410 + n);
      // Left and right by turns, to frame whoever is in the middle.
      if (amount < 0.6) place = place * 0.22 + ((n + turn).isEven ? 0.78 : 0);
      final wide =
          (width * (0.02 + 0.08 * _random(turn, 430 + n)) * (0.4 + amount))
              .round();
      final start = place * width - wide / 2 + lean * height / 2;
      for (var y = 0; y < height; y++) {
        final from = (start - lean * y).round();
        final to = from + wide;
        final row = y * width;
        for (var x = max(0, from); x < min(width, to); x++) {
          if (!_inFront(x, y)) pixels[row + x] ^= 0x00FFFFFF;
        }
        for (var x = max(0, from - edge); x < min(width, from); x++) {
          if (!_inFront(x, y)) pixels[row + x] = first;
        }
        for (var x = max(0, to); x < min(width, to + edge); x++) {
          if (!_inFront(x, y)) pixels[row + x] = second;
        }
      }
    }
  }

  /// Whether the pixel belongs to something standing in front, which effects
  /// pass behind. Near ground does not count: it is as near as the rest of its
  /// row.
  bool _inFront(int x, int y) {
    if (!_layered || settings.depth <= 0) return false;
    final row = y >> 1;
    final near = _round[row * _w + (x >> 1)];
    return near > 110 && near > _behind[row] + 30;
  }

  /// Thin dashes of light across the picture, new ones every frame.
  void _streaks(Uint32List pixels, int tick) {
    final look = settings.look;
    final count = (settings.glitch * 14 * _random(tick, 3)).round();
    for (var n = 0; n < count; n++) {
      final top = (_random(tick, 100 + n) * height).floor();
      final tall = 1 + (_random(tick, 140 + n) * 2.4 * _scale).floor();
      final from = (_random(tick, 180 + n) * width).floor();
      final long = (_random(tick, 220 + n) * width * 0.22).floor();
      final colour = switch (n % 3) {
        0 => look.left,
        1 => look.right,
        _ => 0xFFFFFFFF,
      };
      final packed = _stored(colour);
      for (var y = top; y < min(height, top + tall); y++) {
        for (var x = from; x < min(width, from + long); x++) {
          final under = pixels[y * width + x];
          // Half and half.
          pixels[y * width + x] =
              0xFF000000 | (((under & 0xFEFEFE) + (packed & 0xFEFEFE)) >> 1);
        }
      }
    }
  }

  /// A few frames of negative, either everywhere or in bands. At most one in
  /// every second, so it never strobes.
  void _flip(Uint32List pixels, int tick) {
    final turn = tick ~/ 24;
    final within = tick % 24;
    if (within < 17 || within >= 20) return;
    if (_random(turn, 77) >= settings.invert) return;

    void negate(int top, int bottom) {
      final end = min(height, bottom) * width;
      for (var i = max(0, top) * width; i < end; i++) {
        if (!_inFront(i % width, i ~/ width)) pixels[i] ^= 0x00FFFFFF;
      }
    }

    if (_random(turn, 78) < 0.4) {
      negate(0, height);
      return;
    }
    // Bands one below another, so none flips another back.
    var y = (_random(turn, 79) * height * 0.3).floor();
    for (var n = 0; n < 4 && y < height; n++) {
      final tall = (height * (0.04 + 0.12 * _random(turn, 80 + n))).floor();
      negate(y, y + tall);
      y += tall + (height * (0.05 + 0.2 * _random(turn, 90 + n))).floor();
    }
  }

  /// What every colour becomes, worked out once for 32 levels a channel.
  /// [distant] gives the darker, cooler set for what is far away.
  Uint32List _buildColours({bool distant = false}) {
    final look = settings.look;
    final take = settings.colour.clamp(0.0, 1.0);
    final cel = settings.cel.clamp(0.0, 1.0);
    final deep = settings.shadows.clamp(0.0, 1.0);
    final table = Uint32List(32 * 32 * 32);
    // How wide the change from one band to the next is.
    final soft = 0.04 + 0.46 * (1 - cel);
    for (var i = 0; i < table.length; i++) {
      var r = (i >> 10) * 255 / 31;
      var g = ((i >> 5) & 31) * 255 / 31;
      var b = (i & 31) * 255 / 31;
      final grey = 0.21 * r + 0.72 * g + 0.07 * b;
      var light = ((grey / 255 - 0.5) * 1.18 + 0.48).clamp(0.0, 0.94);
      final warmth = distant ? 0.0 : ((r - b - 6) / 34).clamp(0.0, 1.0);
      final high = max(r, max(g, b)), low0 = min(r, min(g, b));
      // How vivid: skin and wood stay under, paint and cloth go over.
      final vivid = high <= 0
          ? 0.0
          : (((high - low0) / high - 0.62) / 0.28).clamp(0.0, 1.0) *
                (high / 255);
      final hue = high - low0 < 1
          ? const [0.0, 0.0, 0.0]
          : [
              (r - low0) / (high - low0),
              (g - low0) / (high - low0),
              (b - low0) / (high - low0),
            ];
      // Judged by the strongest channel, so pure red or blue is no shadow;
      // only what is bright in all three counts as white.
      var top = max(r, max(g, b)) / 255;
      var bottom = min(r, min(g, b)) / 255;
      // The footage's own colour, pushed hard, for what the neon leaves.
      r = (grey + (r - grey) * 1.6).clamp(0, 255);
      g = (grey + (g - grey) * 1.6).clamp(0, 255);
      b = (grey + (b - grey) * 1.6).clamp(0, 255);
      if (settings.negative) {
        light = 1 - light;
        r = 255 - r;
        g = 255 - g;
        b = 255 - b;
        final was = top;
        top = 1 - bottom;
        bottom = 1 - was;
      }
      // Turning the control up takes in more of the picture at both ends.
      final full = min(1.0, deep * 2);
      final black = _ease((0.26 + 0.26 * deep - top) / 0.2) * full;
      final white = _ease((bottom - 0.86 + 0.3 * deep) / 0.22) * full;

      final at = light * 4;
      final band = min(3.0, at.floorToDouble());
      final part = at - band;
      final t = ((part - 0.5 + soft) / (soft * 2)).clamp(0.0, 1.0);
      final eased = t * t * (3 - 2 * t);
      final step = band + part + (eased - part) * cel;
      final low = min(3, step.floor());
      final between = step - low;

      var packed = 0;
      for (var c = 0; c < 3; c++) {
        final shift = 16 - c * 8;
        double run(List<int> colours) {
          final a = (colours[low] >> shift) & 0xFF;
          final z = (colours[low + 1] >> shift) & 0xFF;
          return a + (z - a) * between;
        }

        final cool = run(look.cool);
        var neon = cool + (run(look.warm) - cool) * warmth;
        final pure = hue[c] * (180 + 75 * light);
        neon += (pure - neon) * vivid * 0.75;
        final own = [r, g, b][c];
        var out = own + (neon - own) * take;
        // The same black and white in every design, with no tint to wander.
        out += (3 - out) * black;
        out += (248 - out) * white;
        // Distance takes light away, red first.
        if (distant) out *= const [0.42, 0.52, 0.72][c];
        packed |= out.round().clamp(0, 255) << shift;
      }
      table[i] = packed;
    }
    return table;
  }
}

/// 0 to 1 with soft ends; anything outside is held at the nearer end.
double _ease(double t) {
  final x = t.clamp(0.0, 1.0);
  return x * x * (3 - 2 * x);
}

/// An ARGB colour as a whole pixel is stored: blue high, red low.
int _stored(int argb) =>
    0xFF000000 |
    ((argb & 0xFF) << 16) |
    (argb & 0xFF00) |
    ((argb >> 16) & 0xFF);

/// A repeatable random number from 0 to 1, so every run draws the same.
double _random(int seed, int salt) {
  var x = (seed * 73856093) ^ (salt * 19349663) ^ 0x5bd1e995;
  x = (x ^ (x >> 13)) * 0x2545F491;
  return ((x ^ (x >> 16)) & 0xFFFFFF) / 0x1000000;
}
