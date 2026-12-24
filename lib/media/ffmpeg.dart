import 'dart:convert';
import 'dart:io';

import 'media_types.dart';

/// The FFmpeg command-line tools, run as separate processes.
class Ffmpeg {
  Ffmpeg(this.ffmpeg, this.ffprobe);

  final String ffmpeg;
  final String ffprobe;

  static Ffmpeg? _found;
  String? _encoder;

  /// Looks beside the app first, then in the project, then on the PATH.
  static Ffmpeg find() => _found ??= _locate();

  static Ffmpeg _locate() {
    final exe = Platform.isWindows ? '.exe' : '';
    final sep = Platform.pathSeparator;
    final folders = [
      Platform.environment['ASCII_STUDIO_FFMPEG'],
      '${File(Platform.resolvedExecutable).parent.path}${sep}ffmpeg',
    ];
    // During development and tests the binaries sit in third_party/.
    var folder = Directory.current;
    for (var i = 0; i < 6; i++) {
      folders.add('${folder.path}${sep}third_party${sep}ffmpeg');
      folder = folder.parent;
    }
    for (final path in folders.nonNulls) {
      if (File('$path${sep}ffmpeg$exe').existsSync()) {
        return Ffmpeg('$path${sep}ffmpeg$exe', '$path${sep}ffprobe$exe');
      }
    }
    return Ffmpeg('ffmpeg', 'ffprobe');
  }

  /// The size a player would show, after rotation and pixel shape.
  Future<VideoInfo> probe(String path) async {
    final json = await _probe(path);
    const unreadable = MediaException('This file could not be read as a video.');
    final streams = (json?['streams'] as List? ?? const [])
        .cast<Map<String, dynamic>>();
    final stream = streams.where((s) => s['codec_type'] == 'video').firstOrNull;
    if (stream == null) throw unreadable;

    var width = stream['width'] as int? ?? 0;
    var height = stream['height'] as int? ?? 0;
    final shape = '${stream['sample_aspect_ratio']}'.split(':');
    final across = int.tryParse(shape.first) ?? 0;
    final down = int.tryParse(shape.last) ?? 0;
    if (across > 0 && down > 0) width = (width * across / down).round();

    for (final data in stream['side_data_list'] as List? ?? const []) {
      final turn = (data as Map)['rotation'];
      if (turn is num && turn.abs() % 180 == 90) {
        (width, height) = (height, width);
      }
    }

    final format = json!['format'] as Map<String, dynamic>?;
    var seconds = double.tryParse('${format?['duration']}');
    seconds ??= await _lastPacketTime(path);
    if (width <= 0 || height <= 0 || seconds == null || seconds <= 0) {
      throw unreadable;
    }
    return (
      width: width,
      height: height,
      duration: Duration(microseconds: (seconds * 1e6).round()),
      hasAudio: streams.any((s) => s['codec_type'] == 'audio'),
    );
  }

  /// How many pictures a second the video holds, or null if it does not say.
  Future<double?> frameRate(String path) async {
    final json = await _probe(path);
    for (final stream in json?['streams'] as List? ?? const []) {
      if ((stream as Map)['codec_type'] != 'video') continue;
      final parts = '${stream['avg_frame_rate']}'.split('/');
      final count = double.tryParse(parts.first);
      final per = double.tryParse(parts.length > 1 ? parts.last : '1');
      if (count == null || per == null || count <= 0 || per <= 0) return null;
      return count / per;
    }
    return null;
  }

  /// The length of a music file.
  Future<Duration> probeAudio(String path) async {
    final json = await _probe(path);
    final streams = json?['streams'] as List? ?? const [];
    final seconds = double.tryParse(
      '${(json?['format'] as Map?)?['duration']}',
    );
    if (!streams.any((s) => (s as Map)['codec_type'] == 'audio') ||
        seconds == null ||
        seconds <= 0) {
      throw const MediaException('This file has no sound that can be read.');
    }
    return Duration(microseconds: (seconds * 1e6).round());
  }

  Future<Map<String, dynamic>?> _probe(String path) async {
    final result = await _run(ffprobe, [
      '-v', 'error',
      '-show_entries',
      'stream=codec_type,width,height,sample_aspect_ratio,avg_frame_rate'
          ':stream_side_data=rotation:format=duration',
      '-of', 'json',
      path,
    ]);
    if (result.exitCode != 0) return null;
    return jsonDecode(result.stdout as String) as Map<String, dynamic>;
  }

  /// Some recordings carry no duration, so read it from the packets.
  Future<double?> _lastPacketTime(String path) async {
    final result = await _run(ffprobe, [
      '-v', 'error',
      '-select_streams', 'v:0',
      '-show_entries', 'packet=pts_time',
      '-of', 'csv=p=0',
      path,
    ]);
    double? last;
    for (final line in const LineSplitter().convert(result.stdout as String)) {
      final time = double.tryParse(line.split(',').first);
      if (time != null && (last == null || time > last)) last = time;
    }
    return last;
  }

  /// The fastest H.264 encoder that actually works on this computer.
  Future<String> encoder() async {
    if (_encoder != null) return _encoder!;
    final candidates = [
      if (Platform.isMacOS) 'h264_videotoolbox',
      'h264_nvenc', // NVIDIA
      'h264_amf', // AMD
      'h264_qsv', // Intel
      if (Platform.isWindows) 'h264_mf',
      'libopenh264',
      'mpeg4',
    ];
    for (final name in candidates) {
      final result = await _run(ffmpeg, [
        '-v', 'error',
        '-f', 'lavfi', '-i', 'color=black:size=640x360:rate=30',
        '-frames:v', '3',
        '-pix_fmt', 'yuv420p',
        '-c:v', name,
        '-f', 'null', '-',
      ]);
      if (result.exitCode == 0) return _encoder = name;
    }
    throw const MediaException('No video encoder works on this computer.');
  }

  Future<ProcessResult> _run(String program, List<String> arguments) async {
    try {
      return await Process.run(
        program,
        arguments,
        stdoutEncoding: utf8,
        stderrEncoding: const Utf8Codec(allowMalformed: true),
      );
    } on ProcessException {
      throw const MediaException(
        'The video engine (FFmpeg) is missing. Reinstall the app.',
      );
    }
  }
}

/// Encoders that run on the graphics card.
bool isHardwareEncoder(String name) =>
    const ['h264_nvenc', 'h264_amf', 'h264_qsv', 'h264_videotoolbox']
        .contains(name);
