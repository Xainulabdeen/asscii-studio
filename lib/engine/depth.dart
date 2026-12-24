import 'dart:math';
import 'dart:typed_data';

import 'ascii_renderer.dart';
import 'frame_composer.dart';
import 'sticker.dart';

/// How near every part of a picture is: 255 is closest, 0 furthest. It covers
/// the whole picture, at whatever resolution it was read.
class DepthMap {
  const DepthMap(this.near, this.width, this.height, {this.still = false});

  final Uint8List near;
  final int width;
  final int height;

  /// Read from a photo, which can be given a 2.5D move of its own.
  final bool still;

  DepthMap asStill() => DepthMap(near, width, height, still: true);

  /// From a depth model's scores, where bigger is nearer and the scale means
  /// nothing. The nearest and furthest 2 % are clipped, so one stray pixel
  /// does not flatten everything else.
  factory DepthMap.fromScores(Float32List scores, int width, int height) {
    final sample = Float32List.fromList([
      for (var i = 0; i < scores.length; i += 7) scores[i],
    ])..sort();
    final low = sample[(sample.length * 0.02).floor()];
    final high = sample[(sample.length * 0.98).floor()];
    final span = max(high - low, 1e-6);
    final near = Uint8List(width * height);
    for (var i = 0; i < near.length; i++) {
      near[i] = ((scores[i] - low) / span * 255).clamp(0, 255).toInt();
    }
    return DepthMap(near, width, height);
  }

  /// Fills a plane of [w] by [h] pixels from this map, blending between points.
  void spread(Uint8List into, int w, int h) {
    final columns = Int32List(w);
    final parts = Int32List(w);
    for (var x = 0; x < w; x++) {
      final at = ((x + 0.5) * width / w - 0.5).clamp(0.0, width - 1.0);
      columns[x] = min(width - 2 < 0 ? 0 : width - 2, at.floor());
      parts[x] = ((at - columns[x]) * 256).round();
    }
    final step = width > 1 ? 1 : 0;
    for (var y = 0; y < h; y++) {
      final at = ((y + 0.5) * height / h - 0.5).clamp(0.0, height - 1.0);
      final row = min(height - 2 < 0 ? 0 : height - 2, at.floor());
      final down = ((at - row) * 256).round();
      final top = row * width;
      final below = height > 1 ? top + width : top;
      for (var x = 0; x < w; x++) {
        final c = columns[x], part = parts[x];
        final a = near[top + c] * (256 - part) + near[top + c + step] * part;
        final b = near[below + c] * (256 - part) + near[below + c + step] * part;
        into[y * w + x] = (a * (256 - down) + b * down) >> 16;
      }
    }
  }

  /// The map for an output frame in which the picture sits [at]. Bars beside
  /// the picture take the depth of its edge, so no edge shows where none is.
  /// Kept at a quarter of the frame's size, about as fine as the depth is.
  DepthMap placed(Placement at, int outWidth, int outHeight) {
    final w = max(2, outWidth >> 2), h = max(2, outHeight >> 2);
    final out = Uint8List(w * h);
    for (var y = 0; y < h; y++) {
      final v = ((y + 0.5) * outHeight / h - at.top) / at.height;
      final row = (v * height).floor().clamp(0, height - 1) * width;
      for (var x = 0; x < w; x++) {
        final u = ((x + 0.5) * outWidth / w - at.left) / at.width;
        out[y * w + x] = near[row + (u * width).floor().clamp(0, width - 1)];
      }
    }
    return DepthMap(out, w, h, still: still);
  }

  /// Puts an uploaded add-on in front of everything, where it can be seen.
  /// [outWidth] and [outHeight] are those of the frame this map was placed in.
  void bring(Sticker sticker, Uint8List pixels, int outWidth, int outHeight) {
    for (var y = 0; y < height; y++) {
      final sy = (y + 0.5) * outHeight / height - sticker.top;
      if (sy < 0 || sy >= sticker.height) continue;
      final row = (sy * sticker.sourceHeight ~/ sticker.height);
      for (var x = 0; x < width; x++) {
        final sx = (x + 0.5) * outWidth / width - sticker.left;
        if (sx < 0 || sx >= sticker.width) continue;
        final column = (sx * sticker.sourceWidth ~/ sticker.width);
        final i = (row * sticker.sourceWidth + column) * 4;
        var cover = pixels[i + 3];
        // As when it is laid on: in a glow, black is not there at all.
        if (sticker.glow) {
          cover =
              cover * max(pixels[i], max(pixels[i + 1], pixels[i + 2])) ~/ 255;
        }
        if (cover * sticker.opacity > 96) near[y * width + x] = 255;
      }
    }
  }
}

/// Steadies depth from one frame to the next, so layers do not flicker. A
/// large change is a new shot, and is taken as it is.
class DepthSmoother {
  DepthMap? _last;

  /// Forgets the last frame, at the start of another clip.
  void reset() => _last = null;

  DepthMap add(DepthMap next) {
    final last = _last;
    if (last == null ||
        last.width != next.width ||
        last.height != next.height) {
      return _last = next;
    }
    var change = 0;
    for (var i = 0; i < next.near.length; i++) {
      change += (next.near[i] - last.near[i]).abs();
    }
    if (change > next.near.length * 34) return _last = next;
    final near = Uint8List(next.near.length);
    for (var i = 0; i < near.length; i++) {
      near[i] = (last.near[i] * 2 + next.near[i] * 3 + 2) ~/ 5;
    }
    return _last = DepthMap(near, next.width, next.height);
  }
}

/// A 2.5D move: near things slide one way and far things the other, by at
/// most [reach] pixels. Only the columns from [left] to [right], where the
/// picture is, take part. [depth] covers the frame, and is moved to match.
RawFrame sway(
  RawFrame picture,
  DepthMap depth,
  double reach, {
  required int left,
  required int right,
}) {
  final width = picture.width, height = picture.height;
  if (right - left < 2 || reach == 0) return picture;

  // Nearness 140 stays still.
  Int32List slides(double reach) => Int32List.fromList([
    for (var near = 0; near < 256; near++)
      ((near - 140) * reach / 128).round().clamp(-reach.abs().ceil(),
          reach.abs().ceil()),
  ]);

  // Half the picture's size each way, which is finer than the depth itself.
  final w = (width + 1) >> 1, h = (height + 1) >> 1;
  final plane = Uint8List(w * h);
  depth.spread(plane, w, h);

  final from = Uint32List.view(
    picture.rgba.buffer,
    picture.rgba.offsetInBytes,
    width * height,
  );
  final out = Uint8List.fromList(picture.rgba);
  final to = Uint32List.view(out.buffer);
  final move = slides(reach);
  for (var y = 0; y < height; y++) {
    final row = y * width;
    final near = (y >> 1) * w;
    for (var x = left; x < right; x++) {
      var at = x + move[plane[near + (x >> 1)]];
      at = at < left ? left : (at >= right ? right - 1 : at);
      to[row + x] = from[row + at];
    }
  }

  // The map slides by the same share of its own width.
  final shrink = depth.width / width;
  final moved = slides(reach * shrink);
  final first = (left * shrink).floor();
  final end = min(depth.width, (right * shrink).ceil());
  final line = Uint8List(depth.width);
  for (var row = 0; row < depth.near.length; row += depth.width) {
    line.setRange(0, depth.width, depth.near, row);
    for (var x = first; x < end; x++) {
      var at = x + moved[line[x]];
      at = at < first ? first : (at >= end ? end - 1 : at);
      depth.near[row + x] = line[at];
    }
  }
  return RawFrame(out, width, height);
}
