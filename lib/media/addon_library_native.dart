import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import '../engine/sticker.dart';
import '../project/project.dart';
import '../project/stickers.dart';
import 'ffmpeg.dart';
import 'media_types.dart';

/// Longest part of an upload that is used: add-ons are short loops.
const addonLimit = Duration(seconds: 10);

/// Frames are kept no larger than this on their longer side.
const _largest = 960;

const _stillCodecs = {'png', 'mjpeg', 'bmp'};

/// The add-ons the person has uploaded. Each file is copied into the app's own
/// folder and listed in an index, so it is there the next time too.
class AddonLibrary {
  AddonLibrary({String? root}) : root = root ?? _defaultRoot();

  final String root;
  final items = <AddonAsset>[];

  bool get supported =>
      Platform.isWindows || Platform.isMacOS || Platform.isLinux;

  final _frames = <String, Frames>{};
  final _decoding = <String, Future<Frames>>{};
  Directory? _cache;
  Future<void>? _loading;

  static String _defaultRoot() {
    final env = Platform.environment;
    final sep = Platform.pathSeparator;
    final base =
        env['ASCII_STUDIO_HOME'] ??
        (Platform.isWindows
            ? '${env['APPDATA']}${sep}ASCII Studio'
            : Platform.isMacOS
            ? '${env['HOME']}/Library/Application Support/ASCII Studio'
            : '${env['HOME']}/.local/share/ascii_studio');
    return '$base${sep}addons';
  }

  String get _index => '$root${Platform.pathSeparator}index.json';

  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    if (!supported) return;
    _clearOldCaches();
    final index = File(_index);
    if (!await index.exists()) return;
    try {
      final entries = jsonDecode(await index.readAsString()) as List;
      for (final entry in entries.cast<Map<String, dynamic>>()) {
        final asset = AddonAsset(
          file: '$root${Platform.pathSeparator}${entry['file']}',
          name: entry['name'] as String,
          width: entry['width'] as int,
          height: entry['height'] as int,
          length: Duration(microseconds: entry['length'] as int),
          blend: AddonBlend.values.byName(entry['blend'] as String),
        );
        if (File(asset.file).existsSync()) items.add(asset);
      }
    } on Object {
      // A damaged list is set aside rather than overwritten.
      await index.rename('$_index.damaged');
    }
  }

  Future<void> _save() async {
    await Directory(root).create(recursive: true);
    final entries = [
      for (final a in items)
        {
          'file': a.file.split(Platform.pathSeparator).last,
          'name': a.name,
          'width': a.width,
          'height': a.height,
          'length': a.length.inMicroseconds,
          'blend': a.blend.name,
        },
    ];
    // Written beside and swapped in, so a crash cannot leave half a list.
    final next = File('$_index.new');
    await next.writeAsString(jsonEncode(entries));
    await next.rename(_index);
  }

  /// Copies [path] into the library.
  Future<AddonAsset> add(String path, String name) async {
    await load();
    final info = await _probe(path);
    await Directory(root).create(recursive: true);
    final safe = name.replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '_');
    final file =
        '$root${Platform.pathSeparator}'
        '${DateTime.now().microsecondsSinceEpoch}_$safe';
    await File(path).copy(file);
    final dot = name.lastIndexOf('.');
    final asset = AddonAsset(
      file: file,
      name: dot > 0 ? name.substring(0, dot) : name,
      width: info.width,
      height: info.height,
      length: info.length,
      blend: await _suggestBlend(file, info.codec),
    );
    items.add(asset);
    await _save();
    return asset;
  }

  Future<void> remove(AddonAsset asset) async {
    items.removeWhere((a) => a.file == asset.file);
    await _save();
    // A thumbnail or a decode may still be reading it.
    for (var tries = 0; tries < 20; tries++) {
      try {
        await File(asset.file).delete();
        return;
      } on PathNotFoundException {
        return;
      } on FileSystemException {
        await Future<void>.delayed(const Duration(milliseconds: 150));
      }
    }
    // Still held open. It is no longer listed.
  }

  Future<({int width, int height, Duration length, String codec, bool still})>
  _probe(String path) async {
    const unreadable = MediaException(
      'That add-on could not be read. Use a GIF, MP4, MOV or WebM.',
    );
    final result = await Process.run(Ffmpeg.find().ffprobe, [
      '-v', 'error',
      '-select_streams', 'v:0',
      '-show_entries', 'stream=codec_name,width,height:format=duration',
      '-of', 'json',
      path,
    ]);
    if (result.exitCode != 0) throw unreadable;
    final json = jsonDecode('${result.stdout}') as Map<String, dynamic>;
    final streams = json['streams'] as List? ?? const [];
    if (streams.isEmpty) throw unreadable;
    final stream = streams.first as Map<String, dynamic>;
    final width = stream['width'] as int? ?? 0;
    final height = stream['height'] as int? ?? 0;
    if (width <= 0 || height <= 0) throw unreadable;

    var seconds = double.tryParse('${(json['format'] as Map?)?['duration']}');
    final codec = '${stream['codec_name']}';
    final still =
        _stillCodecs.contains(codec) || seconds == null || seconds < 0.1;
    if (still) seconds = 3;
    var length = Duration(microseconds: (seconds * 1e6).round());
    if (length > addonLimit) length = addonLimit;
    return (
      width: width,
      height: height,
      length: length,
      codec: codec,
      still: still,
    );
  }

  /// FFmpeg's own VP8 and VP9 readers lose transparency; libvpx keeps it.
  List<String> _decoder(String codec) => switch (codec) {
    'vp9' => ['-c:v', 'libvpx-vp9'],
    'vp8' => ['-c:v', 'libvpx'],
    _ => const [],
  };

  /// The first frame, tiny, to look at its corners.
  Future<List<int>> _glance(String file, String codec) async {
    final result = await Process.run(Ffmpeg.find().ffmpeg, [
      '-v', 'error',
      ..._decoder(codec),
      '-i', file,
      '-frames:v', '1',
      '-vf', 'format=rgba,scale=64:64:flags=neighbor',
      '-f', 'rawvideo', '-pix_fmt', 'rgba',
      'pipe:1',
    ], stdoutEncoding: null);
    return result.stdout as List<int>;
  }

  static List<List<int>> _corners(List<int> pixels) => [
    for (final (x, y) in const [(1, 1), (62, 1), (1, 62), (62, 62)])
      [for (var c = 0; c < 3; c++) pixels[(y * 64 + x) * 4 + c]],
  ];

  /// Keeps transparency if there is any; otherwise drops a plain backdrop.
  Future<AddonBlend> _suggestBlend(String file, String codec) async {
    final pixels = await _glance(file, codec);
    if (pixels.length < 64 * 64 * 4) return AddonBlend.normal;
    for (var i = 3; i < 64 * 64 * 4; i += 4) {
      if (pixels[i] < 250) return AddonBlend.normal;
    }
    final corners = _corners(pixels);
    bool most(bool Function(int r, int g, int b) test) =>
        corners.where((c) => test(c[0], c[1], c[2])).length >= 3;
    if (most((r, g, b) => max(r, max(g, b)) < 24)) return AddonBlend.glow;
    if (most((r, g, b) => g > 140 && r < 120 && b < 120)) {
      return AddonBlend.green;
    }
    if (most((r, g, b) => min(r, min(g, b)) > 238)) return AddonBlend.white;
    return AddonBlend.normal;
  }

  String _key(MediaLayer layer, int fps) =>
      '${layer.file}|${layer.blend.name}|$fps';

  /// The decoded frames of [layer], if they are ready.
  Frames? ready(MediaLayer layer, int fps) => _frames[_key(layer, fps)];

  /// Decodes [layer]'s clip once, at [fps], into a file of raw frames.
  Future<Frames> frames(MediaLayer layer, int fps) {
    final key = _key(layer, fps);
    final done = _frames[key];
    if (done != null) return Future.value(done);
    return _decoding[key] ??= _decode(layer, fps)
        .then((frames) => _frames[key] = frames)
        .whenComplete(() {
          // A block, so the removed future is not waited for: it is this one.
          _decoding.remove(key);
        });
  }

  Future<Frames> _decode(MediaLayer layer, int fps) async {
    if (!File(layer.file).existsSync()) {
      throw MediaException('The add-on "${layer.name}" is missing.');
    }
    final info = await _probe(layer.file);
    final scale = min(1.0, _largest / max(info.width, info.height));
    final width = max(2, (info.width * scale).round());
    final height = max(2, (info.height * scale).round());

    var key = '';
    if (layer.blend == AddonBlend.green || layer.blend == AddonBlend.white) {
      // The backdrop's own colour, if the corners show one.
      var colour = layer.blend == AddonBlend.green ? '00ff00' : 'ffffff';
      final pixels = await _glance(layer.file, info.codec);
      if (pixels.length >= 64 * 64 * 4) {
        final c = _corners(pixels).first;
        final fits = layer.blend == AddonBlend.green
            ? c[1] > c[0] + 40 && c[1] > c[2] + 40
            : min(c[0], min(c[1], c[2])) > 220;
        if (fits) {
          colour = [for (final v in c) v.toRadixString(16).padLeft(2, '0')]
              .join();
        }
      }
      final reach = layer.blend == AddonBlend.green ? '0.22:0.06' : '0.08:0.05';
      key = 'colorkey=0x$colour:$reach,';
    }

    final cache = _cache ??= await Directory.systemTemp.createTemp(
      'ascii_addons_',
    );
    final out =
        '${cache.path}${Platform.pathSeparator}'
        '${DateTime.now().microsecondsSinceEpoch}.rgba';
    final result = await Process.run(Ffmpeg.find().ffmpeg, [
      '-v', 'error', '-y',
      ..._decoder(info.codec),
      '-i', layer.file,
      '-t', '${addonLimit.inSeconds}',
      '-map', '0:v:0',
      '-vf',
      '${info.still ? '' : 'fps=$fps,'}format=rgba,${key}scale=$width:$height:flags=area',
      '-f', 'rawvideo', '-pix_fmt', 'rgba',
      out,
    ]);
    final bytes = File(out).existsSync() ? await File(out).length() : 0;
    final count = bytes ~/ (width * height * 4);
    if (result.exitCode != 0 || count == 0) {
      throw MediaException('The add-on "${layer.name}" could not be read.');
    }
    return (file: out, width: width, height: height, count: count);
  }

  /// Caches outlive a window that is simply closed, so sweep up old ones.
  void _clearOldCaches() {
    final old = DateTime.now().subtract(const Duration(hours: 12));
    try {
      for (final entry in Directory.systemTemp.listSync()) {
        final name = entry.path.split(Platform.pathSeparator).last;
        if (entry is Directory &&
            name.startsWith('ascii_addons_') &&
            entry.statSync().modified.isBefore(old)) {
          entry.deleteSync(recursive: true);
        }
      }
    } on FileSystemException {
      // Another copy of the app may be using one.
    }
  }

  /// Removes the decoded frames.
  void close() {
    closeStickerFiles();
    _frames.clear();
    try {
      _cache?.deleteSync(recursive: true);
    } on FileSystemException {
      // Left for the next sweep.
    }
    _cache = null;
  }
}

final _open = <String, RandomAccessFile>{};

/// The pixels of one frame of an add-on. Each thread keeps its own handles.
Uint8List stickerPixels(Sticker s) {
  final file = _open[s.file] ??= File(s.file).openSync();
  final size = s.sourceWidth * s.sourceHeight * 4;
  final pixels = Uint8List(size);
  file.setPositionSync(s.frame * size);
  file.readIntoSync(pixels);
  return pixels;
}

void closeStickerFiles() {
  for (final file in _open.values) {
    file.closeSync();
  }
  _open.clear();
}
