import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

import '../engine/ascii_renderer.dart';
import '../engine/ascii_settings.dart';
import '../engine/frame_composer.dart';
import '../engine/look.dart';
import '../engine/sticker.dart';
import '../project/project.dart';
import 'media_types.dart';
import 'web_save.dart';

/// The browser build edits pictures only: video, music and video export are
/// handled by the desktop app.

const _desktopOnly = MediaException(
  'Video and music need the desktop app for now.',
);

bool get videoSupported => false;

/// Browsers have no file paths, so picked files are kept here by made-up ones.
final _picked = <String, Uint8List>{};

Future<String> pickedPath(PlatformFile file) async {
  final path = 'picked/${_picked.length}/${file.name}';
  _picked[path] = await file.readAsBytes();
  return path;
}

Future<Uint8List> readPath(String path) async =>
    _picked[path] ??
    (throw const MediaException('Browsers cannot open a file by its path.'));

bool pathExists(String path) => _picked.containsKey(path);

Future<VideoInfo> probeVideo(String path) async => throw _desktopOnly;

Future<Duration> probeAudio(String path) async => throw _desktopOnly;

Future<SavedFile?> saveSound(Clip clip, String name) async =>
    throw _desktopOnly;

Future<String> describeEngine() async => 'BROWSER · PICTURES ONLY';

Future<SavedFile?> saveBytes(Uint8List bytes, String name, String mimeType) =>
    saveExport(bytes, name, mimeType);

Future<SavedFile?> saveRendered(RenderedVideo video, String name) async =>
    throw _desktopOnly;

void discard(RenderedVideo video) {}

Future<void> openSaved(String path, {bool inFolder = false}) async {}

Future<RawFrame> videoFrameAt(
  String path,
  Duration time, {
  required Duration total,
  required int width,
  required int height,
}) async => throw _desktopOnly;

/// The browser draws playback on its one thread.
Future<LiveRenderer?> startLiveRenderer({
  required int width,
  required int height,
  required AsciiSettings settings,
  required GlyphAtlas atlas,
  List<Sprite> sprites = const [],
  LookSettings? look,
}) async => null;

Stream<RawFrame> videoFrames(
  String path, {
  required Duration start,
  required double speed,
  required int fps,
  required int width,
  required int height,
  required int count,
}) => Stream.error(_desktopOnly);

Future<Sound?> soundFor(Project project, Duration from) async => null;

Future<RenderedVideo> renderVideo(
  Project project, {
  required Stream<TimelineFrame> frames,
  required GlyphAtlas atlas,
  required List<Sprite> sprites,
  required Int32List Function(Duration time) overlayAt,
  required List<Sticker> Function(Duration time) stickersAt,
  required ProgressCallback onProgress,
  required CancelToken cancel,
}) async => throw _desktopOnly;
