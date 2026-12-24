import 'dart:math';
import 'dart:typed_data';

import '../engine/ascii_renderer.dart';
import '../engine/frame_composer.dart';
import '../engine/image_codec.dart';
import '../media/media.dart';
import 'composer.dart';
import 'project.dart';

/// The size to decode a clip at, given the size it covers in the output.
typedef SizeFor = ({int width, int height}) Function(double width, double height);

/// Enough source pixels for every character cell, zoomed or not, and no more.
SizeFor cellSizes(int cellWidth) {
  final cellHeight = cellHeightFor(cellWidth);
  return (width, height) => (
    width: max(2, (width * 3 / cellWidth).ceil()),
    height: max(2, (height * 3 / cellHeight).ceil()),
  );
}

/// The whole picture, for the "Original" view, up to [most] pixels wide.
SizeFor fullSizes(int most) => (width, height) {
  final scale = min(1.0, most / max(width, height));
  return (
    width: max(2, (width * scale).round()),
    height: max(2, (height * scale).round()),
  );
};

/// The footage at [scale] times the size it covers in the output.
SizeFor scaledSizes(double scale) => (width, height) => (
  width: max(2, (width * scale).round()),
  height: max(2, (height * scale).round()),
);

/// The path of the plain black card.
const blankPath = 'blank:';

final _blank = RawFrame(
  Uint8List.fromList([
    for (var i = 0; i < 16 * 9; i++) ...[0, 0, 0, 255],
  ]),
  16,
  9,
);

/// Decoded still pictures, so each is read only once.
final _stills = <String, RawFrame>{};

Future<RawFrame> still(String path) async {
  if (path == blankPath) return _blank;
  final cached = _stills[path];
  if (cached != null) return cached;
  if (_stills.length >= 8) _stills.remove(_stills.keys.first);
  return _stills[path] = await decodeImage(
    await readPath(path),
    maxSide: 1920,
  );
}

({int width, int height}) _decodeSize(
  Project project,
  Clip clip,
  SizeFor sizeFor,
) {
  final size = project.frameSize;
  final at = placementFor(
    clip.copyWith(zoom: ZoomMode.none),
    Duration.zero,
    size.width,
    size.height,
  );
  return sizeFor(at.width, at.height);
}

/// The frame shown at [time].
Future<TimelineFrame?> frameAt(
  Project project,
  Duration time,
  SizeFor sizeFor,
) async {
  final entry = project.clipAt(time);
  if (entry == null) return null;
  final clip = entry.clip;
  var local = time - entry.at;
  if (local > clip.length) local = clip.length;
  final wanted = _decodeSize(project, clip, sizeFor);
  final source = clip.isImage
      ? shrink(await still(clip.path), wanted.width, wanted.height)
      : await videoFrameAt(
          clip.path,
          clip.sourceAt(local),
          total: clip.sourceDuration,
          width: wanted.width,
          height: wanted.height,
        );
  final size = project.frameSize;
  return (
    time: time,
    source: source,
    at: placementFor(clip, local, size.width, size.height),
    clip: clip.id,
  );
}

/// Every frame from number [first] up to the end of the edit, in order.
Stream<TimelineFrame> timelineFrames(
  Project project, {
  required int first,
  required SizeFor sizeFor,
}) async* {
  final fps = project.fps;
  final end = project.frameCount;
  final size = project.frameSize;
  int number(Duration time) => (time.inMicroseconds * fps / 1e6).round();

  for (final entry in project.placed) {
    final clip = entry.clip;
    final from = max(first, number(entry.at));
    final to = min(end, number(entry.at + clip.length));
    if (to <= from) continue;

    Duration timeOf(int frame) =>
        Duration(microseconds: (frame * 1e6 / fps).round());
    TimelineFrame build(int frame, RawFrame source) {
      final time = timeOf(frame);
      var local = time - entry.at;
      if (local < Duration.zero) local = Duration.zero;
      return (
        time: time,
        source: source,
        at: placementFor(clip, local, size.width, size.height),
        clip: clip.id,
      );
    }

    final wanted = _decodeSize(project, clip, sizeFor);
    if (clip.isImage) {
      final source = shrink(await still(clip.path), wanted.width, wanted.height);
      for (var f = from; f < to; f++) {
        yield build(f, source);
      }
      continue;
    }

    var local = timeOf(from) - entry.at;
    if (local < Duration.zero) local = Duration.zero;
    var frame = from;
    RawFrame? last;
    await for (final source in videoFrames(
      clip.path,
      start: clip.sourceAt(local),
      speed: clip.speed,
      fps: fps,
      width: wanted.width,
      height: wanted.height,
      count: to - from,
    )) {
      last = source;
      yield build(frame++, source);
      if (frame >= to) break;
    }
    // A file that runs out early holds its last picture, to stay in time.
    if (frame < to) {
      last ??= await videoFrameAt(
        clip.path,
        clip.trimEnd,
        total: clip.sourceDuration,
        width: wanted.width,
        height: wanted.height,
      );
      while (frame < to) {
        yield build(frame++, last);
      }
    }
  }
}
