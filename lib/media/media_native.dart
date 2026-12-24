import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

import '../engine/ascii_renderer.dart';
import '../engine/ascii_settings.dart';
import '../engine/depth.dart';
import '../engine/frame_composer.dart';
import '../engine/look.dart';
import '../engine/sticker.dart';
import '../engine/tween.dart';
import '../project/project.dart';
import 'ffmpeg.dart';
import 'depth_feed.dart';
import 'depth_native.dart';
import 'media_types.dart';
import 'render_pool.dart';
import 'sound.dart';

bool get videoSupported =>
    Platform.isWindows || Platform.isMacOS || Platform.isLinux;

Ffmpeg _engine() {
  if (!videoSupported) {
    throw const MediaException('Video and music need the desktop app for now.');
  }
  return Ffmpeg.find();
}

/// Where a picked file can be read from.
Future<String> pickedPath(PlatformFile file) async {
  final path = file.path;
  if (path == null) {
    throw const MediaException('This file is not stored on the device.');
  }
  return path;
}

Future<Uint8List> readPath(String path) async {
  try {
    return await File(path).readAsBytes();
  } on FileSystemException {
    throw MediaException('Could not read $path');
  }
}

bool pathExists(String path) => File(path).existsSync();

Future<VideoInfo> probeVideo(String path) => _engine().probe(path);

Future<Duration> probeAudio(String path) => _engine().probeAudio(path);

/// What will encode the video, for the status bar.
Future<String> describeEngine() async {
  try {
    final encoder = await _engine().encoder();
    final where = isHardwareEncoder(encoder) ? 'GPU' : 'SYSTEM';
    return '${encoder.toUpperCase()} $where · '
        '${RenderPool.defaultSize} RENDER THREADS';
  } on MediaException {
    return 'VIDEO ENGINE MISSING';
  }
}

/// Asks where to save [bytes], or returns null if cancelled.
Future<SavedFile?> saveBytes(
  Uint8List bytes,
  String name,
  String mimeType,
) async {
  final path = await _askWhere(bytes, name, mimeType);
  return path == null ? null : (message: 'Saved to $path', path: path);
}

/// Asks where to put a finished video and copies it there. The file can be far
/// too big to hold in memory, so the dialog gets no bytes of its own.
Future<SavedFile?> saveRendered(RenderedVideo video, String name) async {
  final path = await _askWhere(Uint8List(0), name, 'video/mp4');
  if (path == null) return null;
  await File(video.path).copy(path);
  return (message: 'Saved to $path', path: path);
}

Future<String?> _askWhere(Uint8List bytes, String name, String mimeType) async {
  final saved = await FilePicker.saveFile(
    fileName: name,
    bytes: bytes,
    mimeType: mimeType,
    dialogTitle: 'Export',
  );
  if (saved == null) return null;
  return saved.isScheme('file') ? saved.toFilePath() : saved.toString();
}

/// Removes a finished video that is no longer wanted.
void discard(RenderedVideo video) {
  try {
    File(video.path).parent.deleteSync(recursive: true);
  } on FileSystemException {
    // Left for the system's temp cleanup.
  }
}

/// Shows an exported file with the system's own player or file browser.
Future<void> openSaved(String path, {bool inFolder = false}) async {
  if (Platform.isWindows) {
    await Process.run('explorer.exe', inFolder ? ['/select,', path] : [path]);
  } else if (Platform.isMacOS) {
    await Process.run('open', inFolder ? ['-R', path] : [path]);
  } else {
    await Process.run('xdg-open', [inFolder ? File(path).parent.path : path]);
  }
}

/// Threads to draw playback with, so it keeps pace with 60 frames a second.
Future<LiveRenderer?> startLiveRenderer({
  required int width,
  required int height,
  required AsciiSettings settings,
  required GlyphAtlas atlas,
  List<Sprite> sprites = const [],
  LookSettings? look,
}) async => _Live(
  await RenderPool.start(
    width: width,
    height: height,
    settings: settings,
    atlas: atlas,
    sprites: sprites,
    look: look,
    size: min(RenderPool.defaultSize, 8),
    rgba: true,
  ),
  width,
  height,
);

class _Live implements LiveRenderer {
  _Live(this._pool, this._width, this._height);

  final RenderPool _pool;
  final int _width;
  final int _height;

  @override
  int get size => _pool.size;

  @override
  void update({
    required AsciiSettings settings,
    required GlyphAtlas atlas,
    LookSettings? look,
  }) => _pool.update(settings: settings, atlas: atlas, look: look);

  @override
  Future<RawFrame> render(
    TimelineFrame frame,
    Int32List overlay, {
    List<Sticker> stickers = const [],
    double beat = 0,
    DepthMap? depth,
  }) async => RawFrame(
    await _pool.render(
      frame,
      overlay,
      stickers: stickers,
      beat: beat,
      depth: depth,
    ),
    _width,
    _height,
  );

  @override
  void close() => _pool.close();
}

/// The single picture at [time], or the last one if that is past the end.
Future<RawFrame> videoFrameAt(
  String path,
  Duration time, {
  required Duration total,
  required int width,
  required int height,
}) async {
  final engine = _engine();
  final wanted = width * height * 4;
  // Seeking right to the end yields nothing, so step back if needed.
  for (final margin in const [50, 250, 1000]) {
    var at = total - Duration(milliseconds: margin);
    if (time < at) at = time;
    if (at < Duration.zero) at = Duration.zero;
    final result = await Process.run(engine.ffmpeg, [
      '-v', 'error',
      '-ss', _seconds(at),
      '-i', path,
      '-map', '0:v:0',
      '-frames:v', '1',
      '-vf', 'format=gbrp,scale=$width:$height:flags=area,setsar=1',
      '-f', 'rawvideo', '-pix_fmt', 'rgba',
      'pipe:1',
    ], stdoutEncoding: null);
    final bytes = result.stdout as List<int>;
    if (bytes.length >= wanted) {
      final rgba = Uint8List(wanted)..setRange(0, wanted, bytes);
      return RawFrame(rgba, width, height);
    }
  }
  throw const MediaException('Could not read a frame at this position.');
}

/// [count] pictures from [start], one every 1/[fps] of timeline time, at the
/// given speed. Fewer come if the file ends early. Footage with fewer pictures
/// than that, filmed so or slowed down, has the ones in between made for it.
Stream<RawFrame> videoFrames(
  String path, {
  required Duration start,
  required double speed,
  required int fps,
  required int width,
  required int height,
  required int count,
}) async* {
  final own = await (_rates[path] ??= _engine().frameRate(path));
  final rate = own == null ? fps.toDouble() : own * speed;
  // 29.97 for 30 is close enough to leave alone.
  final short = rate * 1.15 < fps;
  final decoded = _decode(
    path,
    start: start,
    speed: speed,
    rate: short ? rate : fps.toDouble(),
    width: width,
    height: height,
    count: short ? (count * rate / fps).ceil() + 1 : count,
  );
  yield* short ? _smoothed(decoded, rate / fps, count) : decoded;
}

/// Frame rates already asked for.
final _rates = <String, Future<double?>>{};

/// How many in-between pictures are made side by side.
final _making = (Platform.numberOfProcessors ~/ 2).clamp(2, 8);

/// [count] pictures spread over [footage], each [step] of a footage picture
/// after the last.
Stream<RawFrame> _smoothed(
  Stream<RawFrame> footage,
  double step,
  int count,
) async* {
  final source = StreamIterator(footage);
  final held = <RawFrame>[];
  var first = 0;
  final made = Queue<Future<RawFrame>>();
  try {
    for (var k = 0; k < count; k++) {
      final at = k * step;
      final i = (at + 1e-6).floor();
      final t = at - i;
      while (first + held.length <= i + 1 && await source.moveNext()) {
        held.add(source.current);
      }
      while (first < i && held.length > 1) {
        held.removeAt(0);
        first++;
      }
      if (held.isEmpty) break;
      final here = min(i - first, held.length - 1);
      final a = held[here];
      final b = here + 1 < held.length ? held[here + 1] : null;
      made.add(
        b == null || t < 0.01
            ? Future.value(a)
            : (t > 0.99 ? Future.value(b) : (_between(a, b, t)..ignore())),
      );
      if (made.length >= _making) yield await made.removeFirst();
    }
    while (made.isNotEmpty) {
      yield await made.removeFirst();
    }
  } finally {
    await source.cancel();
  }
}

Future<RawFrame> _between(RawFrame a, RawFrame b, double t) async {
  final rgba = await Isolate.run(() => between(a, b, t));
  return RawFrame(rgba, a.width, a.height, from: t < 0.5 ? a : b);
}

Stream<RawFrame> _decode(
  String path, {
  required Duration start,
  required double speed,
  required double rate,
  required int width,
  required int height,
  required int count,
}) async* {
  final decoder = await _Pipe.start(_engine().ffmpeg, [
    '-v', 'error',
    '-ss', _seconds(start),
    // A little extra, so rounding never leaves the last frame out.
    '-t', ((count + 2) / rate * speed).toStringAsFixed(3),
    '-i', path,
    '-map', '0:v:0',
    '-vf',
    [
      'setpts=(PTS-STARTPTS)/$speed',
      'fps=${rate.toStringAsFixed(6)}',
      // Full colour resolution, so cells average exactly.
      'format=gbrp',
      'scale=$width:$height:flags=area',
      'setsar=1',
    ].join(','),
    '-frames:v', '$count',
    '-f', 'rawvideo', '-pix_fmt', 'rgba',
    'pipe:1',
  ]);
  try {
    await for (final rgba in _frames(
      decoder.process.stdout,
      width * height * 4,
    )) {
      yield RawFrame(rgba, width, height);
    }
  } finally {
    decoder.process.kill();
    await decoder.process.exitCode;
  }
}

/// Mixes clip sound and music for a stretch of the edit into a WAV file.
/// Returns false when that stretch is silent.
Future<bool> mixAudio(
  Project project,
  Duration from,
  Duration length,
  String out,
) async {
  final music = project.music;
  final musicOn = music != null && !music.muted && music.volume > 0;
  bool heard(Clip c) => c.hasAudio && !c.muted && c.volume > 0;
  if (length <= Duration.zero) return false;
  if (!musicOn && !project.clips.any(heard)) return false;

  const shape = 'aresample=44100,aformat=channel_layouts=stereo';
  final inputs = <String>[];
  final filters = <String>[];
  final segments = <String>[];
  var input = 0;
  final until = from + length;
  var at = Duration.zero;
  for (var i = 0; i < project.clips.length; i++) {
    final clip = project.clips[i];
    if (at >= until) break;
    at += clip.length;
    final seconds = _seconds(clip.length);
    if (heard(clip)) {
      inputs.addAll([
        '-ss', _seconds(clip.trimStart),
        '-t', _seconds(clip.trimEnd - clip.trimStart),
        '-i', clip.path,
      ]);
      filters.add(
        '[${input++}:a:0]'
        '${[
          ..._tempo(clip.speed),
          shape,
          'volume=${clip.volume}',
          if (clip.fadeIn > 0) 'afade=t=in:d=${clip.fadeIn}',
          if (clip.fadeOut > 0) 'afade=t=out:st=${max(0, clip.length.inMicroseconds / 1e6 - clip.fadeOut)}:d=${clip.fadeOut}',
          'apad',
          'atrim=0:$seconds',
          'asetpts=PTS-STARTPTS',
        ].join(',')}[a$i]',
      );
    } else {
      filters.add('anullsrc=r=44100:cl=stereo,atrim=0:$seconds[a$i]');
    }
    segments.add('[a$i]');
  }
  if (segments.isEmpty) return false;
  filters.add('${segments.join()}concat=n=${segments.length}:v=0:a=1[clips]');

  var result = '[clips]';
  if (musicOn) {
    inputs.addAll([
      '-ss', _seconds(music.trimStart),
      '-t', _seconds(music.trimEnd - music.trimStart),
      '-i', music.path,
    ]);
    // Fade where the music or the edit ends, whichever comes first.
    final room = project.outputLength - music.at;
    final audible = room < music.length ? room : music.length;
    final fadeAt = audible.inMicroseconds / 1e6 - music.fadeOut;
    filters.add(
      '[$input:a:0]'
      '${[
        ..._tempo(music.speed),
        shape,
        'volume=${music.volume}',
        if (music.fadeOut > 0 && fadeAt > 0) 'afade=t=out:st=$fadeAt:d=${music.fadeOut}',
        'adelay=${music.at.inMilliseconds}:all=1',
      ].join(',')}[music]',
    );
    filters.add('[clips][music]amix=inputs=2:duration=first:normalize=0[mix]');
    result = '[mix]';
  }
  filters.add(
    '${result}atrim=start=${_seconds(from)}:duration=${_seconds(length)},'
    'asetpts=PTS-STARTPTS[out]',
  );

  final run = await Process.run(_engine().ffmpeg, [
    '-v', 'error', '-y',
    ...inputs,
    '-filter_complex', filters.join(';'),
    '-map', '[out]',
    '-c:a', 'pcm_s16le',
    out,
  ]);
  if (run.exitCode != 0) {
    final lines = const LineSplitter().convert('${run.stderr}');
    throw MediaException(
      'Could not mix the sound${lines.isEmpty ? '.' : ': ${lines.last}'}',
    );
  }
  return true;
}

/// The sound of a clip's kept part, at the speed it plays at, as a WAV.
Future<void> extractSound(Clip clip, String out) => _sound([
  '-ss', _seconds(clip.trimStart),
  '-t', _seconds(clip.trimEnd - clip.trimStart),
  '-i', clip.path,
  '-map', '0:a:0', '-vn',
  if (clip.speed != 1) ...['-af', _tempo(clip.speed).join(',')],
  '-c:a', 'pcm_s16le', '-f', 'wav',
  out,
]);

/// Writes [wav] to [out] as M4A or WAV if the name says so, and MP3 otherwise.
Future<void> encodeSound(String wav, String out) => _sound([
  '-i', wav,
  ...switch (out.split('.').last.toLowerCase()) {
    'wav' => ['-c:a', 'pcm_s16le', '-f', 'wav'],
    'm4a' => ['-c:a', 'aac', '-b:a', '192k', '-f', 'ipod'],
    _ => ['-c:a', 'libmp3lame', '-q:a', '2', '-f', 'mp3'],
  },
  out,
]);

Future<void> _sound(List<String> arguments) async {
  final run = await Process.run(_engine().ffmpeg, [
    '-v', 'error', '-y',
    ...arguments,
  ]);
  if (run.exitCode != 0) {
    final lines = const LineSplitter().convert('${run.stderr}');
    throw MediaException(
      'Could not save the sound${lines.isEmpty ? '.' : ': ${lines.last}'}',
    );
  }
}

/// Asks where to put a clip's sound and writes it there.
Future<SavedFile?> saveSound(Clip clip, String name) async {
  final temp = await Directory.systemTemp.createTemp('ascii_sound_');
  try {
    // Read before asking, so choosing the video itself cannot empty it first.
    final wav = '${temp.path}${Platform.pathSeparator}sound.wav';
    await extractSound(clip, wav);
    final path = await _askWhere(Uint8List(0), name, 'audio/mpeg');
    if (path == null) return null;
    await encodeSound(wav, path);
    return (message: 'Saved to $path', path: path);
  } finally {
    await temp.delete(recursive: true);
  }
}

/// Changes speed without changing pitch. One step handles down to half.
List<String> _tempo(double speed) => [
  if (speed == 1)
    ...[]
  else if (speed < 0.5) ...[
    'atempo=0.5',
    'atempo=${speed / 0.5}',
  ] else
    'atempo=$speed',
];

/// The sound from [from] to the end of the edit, or null if it is silent.
Future<Sound?> soundFor(Project project, Duration from) async {
  if (!videoSupported) return null;
  final temp = await Directory.systemTemp.createTemp('ascii_sound_');
  final wav = File('${temp.path}${Platform.pathSeparator}mix.wav');
  try {
    if (await mixAudio(project, from, project.outputLength - from, wav.path)) {
      return WavSound(wav);
    }
  } catch (_) {
    await temp.delete(recursive: true);
    rethrow;
  }
  await temp.delete(recursive: true);
  return null;
}

/// Decoder → render threads → encoder, all running at once with no frame files
/// in between.
Future<RenderedVideo> renderVideo(
  Project project, {
  required Stream<TimelineFrame> frames,
  required GlyphAtlas atlas,
  required List<Sprite> sprites,
  required Int32List Function(Duration time) overlayAt,
  required List<Sticker> Function(Duration time) stickersAt,
  required ProgressCallback onProgress,
  required CancelToken cancel,
}) async {
  onProgress(0, 'Starting engine');
  final engine = _engine();
  final size = project.frameSize;
  final encoderName = await engine.encoder();
  final total = max(1, project.frameCount);

  final temp = await Directory.systemTemp.createTemp('ascii_studio_');
  final output = '${temp.path}${Platform.pathSeparator}ascii.mp4';
  final wav = '${temp.path}${Platform.pathSeparator}mix.wav';
  RenderPool? pool;
  _Pipe? encoder;
  final readers = <DepthReader>[];
  var finished = false;
  try {
    onProgress(0, 'Mixing sound');
    final sound = await mixAudio(
      project,
      Duration.zero,
      project.outputLength,
      wav,
    );
    cancel.throwIfCancelled();
    pool = await RenderPool.start(
      width: size.width,
      height: size.height,
      settings: project.settings,
      atlas: atlas,
      sprites: sprites,
      look: project.look,
    );
    cancel.throwIfCancelled();

    const bt709 = [
      '-color_range', 'tv',
      '-colorspace', 'bt709',
      '-color_primaries', 'bt709',
      '-color_trc', 'bt709',
    ];
    encoder = await _Pipe.start(engine.ffmpeg, [
      '-v', 'error', '-y',
      '-f', 'rawvideo', '-pix_fmt', 'nv12',
      '-video_size', '${size.width}x${size.height}',
      '-framerate', '${project.fps}',
      ...bt709,
      '-i', 'pipe:0',
      if (sound) ...['-i', wav],
      '-map', '0:v:0',
      if (sound) ...['-map', '1:a:0', '-c:a', 'aac', '-b:a', '192k'],
      '-c:v', encoderName,
      if (encoderName == 'h264_amf') ...['-quality', 'quality'],
      '-b:v', _bitrate(size.width * size.height, project.fps),
      ...bt709,
      '-movflags', '+faststart',
      output,
    ]);
    // The encoder writes to the file, so its output only needs emptying.
    encoder.process.stdout.drain<void>().ignore();
    encoder.process.stdin.done.ignore();

    var written = 0;
    final styling = Queue<Future<Uint8List>>();
    final sink = encoder;

    Future<void> writeOldest() async {
      final frame = await styling.removeFirst();
      cancel.throwIfCancelled();
      try {
        sink.process.stdin.add(frame);
        await sink.process.stdin.flush();
      } catch (_) {
        throw MediaException(await sink.failure('The encoder stopped'));
      }
      written++;
      onProgress(
        min(0.99, written / total),
        'Rendering frame $written of ${max(total, written)}',
      );
    }

    int? heldClip;
    int? heldTwos;
    Future<Uint8List>? held;
    DepthFeed? depths;
    if ((project.look?.usesDepth ?? false) && DepthReader.available) {
      // Reading depth is the slow part, so several readers share it.
      for (var i = 0; i < _depthReaders; i++) {
        readers.add(await DepthReader.start(threads: _depthThreads));
      }
      depths = DepthFeed(readers);
    }
    final stills = {
      for (final clip in project.clips)
        if (clip.isImage) clip.id,
    };
    // Then only enough waits in line to keep each reader busy.
    final ahead = depths == null ? pool.size * 2 : readers.length * 2;
    await for (final frame in frames) {
      cancel.throwIfCancelled();
      // "On twos": a picture is held until the next twelfth of a second.
      final twos = twosAt(frame.time);
      if (project.onTwos && twos == heldTwos && frame.clip == heldClip) {
        styling.add(held!);
      } else {
        final overlay = overlayAt(frame.time);
        final stickers = stickersAt(frame.time);
        final beat = beatAt(frame.time);
        final painting = pool;
        Future<Uint8List> paint(DepthMap? depth) => painting.render(
          frame,
          overlay,
          stickers: stickers,
          beat: beat,
          depth: depth,
        );
        held = depths == null
            ? paint(null)
            : depths
                  .of(frame, still: stills.contains(frame.clip))
                  .then(paint);
        held.ignore();
        heldClip = frame.clip;
        heldTwos = twos;
        styling.add(held);
      }
      // Enough to keep every thread busy without filling memory.
      if (styling.length >= ahead) await writeOldest();
    }
    while (styling.isNotEmpty) {
      await writeOldest();
    }
    if (written == 0) {
      throw const MediaException('There is nothing to render.');
    }

    onProgress(0.99, 'Finishing file');
    await encoder.process.stdin.close();
    if (await encoder.process.exitCode != 0) {
      throw MediaException(await encoder.failure('The encoder failed'));
    }
    cancel.throwIfCancelled();

    finished = true;
    onProgress(1, 'Done');
    return RenderedVideo(output, frames: written);
  } finally {
    encoder?.process.kill();
    pool?.close();
    for (final reader in readers) {
      reader.close();
    }
    await encoder?.process.exitCode;
    try {
      // A finished video stays until it is discarded.
      await (finished ? File(wav) : temp).delete(recursive: true);
    } on FileSystemException {
      // Left for the system's temp cleanup.
    }
  }
}

/// How many depth readers an export uses, and the threads each has.
final _depthReaders = (Platform.numberOfProcessors ~/ 5).clamp(1, 3);
final _depthThreads = (Platform.numberOfProcessors ~/ 2).clamp(1, 4);

/// A running FFmpeg whose error output is collected as it goes.
class _Pipe {
  _Pipe(this.process, this._errors, this._drained);

  final Process process;
  final StringBuffer _errors;
  final Future<void> _drained;

  static Future<_Pipe> start(String program, List<String> arguments) async {
    final process = await Process.start(program, arguments);
    final errors = StringBuffer();
    final drained = process.stderr
        .transform(const Utf8Decoder(allowMalformed: true))
        .forEach(errors.write);
    return _Pipe(process, errors, drained);
  }

  Future<String> failure(String what) async {
    await _drained;
    final lines = const LineSplitter().convert('$_errors');
    return lines.isEmpty ? '$what.' : '$what: ${lines.last}';
  }
}

/// Cuts a byte stream into frames of [size] bytes.
Stream<Uint8List> _frames(Stream<List<int>> source, int size) async* {
  var frame = Uint8List(size);
  var filled = 0;
  await for (final chunk in source) {
    var taken = 0;
    while (taken < chunk.length) {
      final count = min(size - filled, chunk.length - taken);
      frame.setRange(filled, filled + count, chunk, taken);
      filled += count;
      taken += count;
      if (filled == size) {
        yield frame;
        frame = Uint8List(size);
        filled = 0;
      }
    }
  }
}

String _seconds(Duration d) => (d.inMicroseconds / 1e6).toStringAsFixed(3);

/// Fine characters need plenty of bits to stay sharp.
String _bitrate(int pixels, int fps) {
  final bits = (pixels * fps * 0.4).clamp(4e6, 40e6);
  return '${(bits / 1e6).round()}M';
}
