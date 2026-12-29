import 'dart:collection';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';

import 'engine/ascii_renderer.dart';
import 'engine/ascii_settings.dart';
import 'engine/comic.dart';
import 'engine/cyber.dart';
import 'engine/depth.dart';
import 'engine/frame_composer.dart';
import 'engine/glyph_rasterizer.dart';
import 'engine/image_codec.dart';
import 'engine/look.dart';
import 'engine/retro.dart';
import 'engine/sticker.dart';
import 'media/media.dart';
import 'project/composer.dart';
import 'project/frames.dart';
import 'project/project.dart';
import 'project/stickers.dart';

const _imageTypes = ['png', 'jpg', 'jpeg', 'webp', 'bmp', 'gif'];
const _videoTypes = ['mp4', 'mov', 'mkv', 'webm', 'avi', 'm4v', 'wmv', 'flv'];
const _musicTypes = [
  'mp3', 'wav', 'm4a', 'aac', 'ogg', 'flac', 'opus',
  // A video gives its sound.
  'mp4', 'mov', 'mkv', 'webm', 'avi', 'm4v',
];
const _addonTypes = ['gif', 'mp4', 'mov', 'webm', 'mkv', 'apng', 'png', 'webp'];

/// What the saved notice is about.
enum SavedKind { video, picture, sound, project }

/// [serial] tells one save from the next, so each gets its own celebration.
typedef SavedNotice = ({
  SavedKind kind,
  String? path,
  String detail,
  int serial,
});

/// Painted styles play back no larger than this, to keep up.
const _livePreview = 960;
const projectType = 'asciiproj';
const thumbnailCount = 10;

/// What the inspector is working on.
sealed class Selection {
  const Selection();
}

class ClipSelection extends Selection {
  const ClipSelection(this.id);
  final int id;
}

class LayerSelection extends Selection {
  const LayerSelection(this.id);
  final int id;
}

class MusicSelection extends Selection {
  const MusicSelection();
}

enum Panel {
  media('MEDIA', '[+]'),
  edit('EDIT', '-/-'),
  style('STYLE', '#@:'),
  addons('ADD-ONS', '<3'),
  text('TEXT', 'Aa_'),
  audio('AUDIO', '~^~');

  const Panel(this.label, this.glyph);

  final String label;

  /// The ASCII icon on the rail.
  final String glyph;
}

/// Everything the editor shows, and the actions that change it.
class StudioController extends ChangeNotifier {
  StudioController({AddonLibrary? library})
    : library = library ?? AddonLibrary() {
    _loadLibrary();
  }

  /// The add-ons uploaded so far, kept between sessions.
  final AddonLibrary library;
  final addonThumbnails = <String, ui.Image>{};

  /// The style picker is open over the editor.
  bool pickingStyle = false;
  bool _styleChosen = false;

  /// The first picture of the edit in each style, for the picker.
  final styleThumbnails = <VideoStyle, ui.Image>{};
  Painter? _painter;

  Project project = const Project();
  final _undo = <Project>[];
  final _redo = <Project>[];
  String? _mergeKey;
  DateTime _mergeAt = DateTime(0);

  Selection? selection;
  Panel panel = Panel.media;

  /// The playhead, in timeline time.
  Duration position = Duration.zero;

  /// Show the footage as it is instead of the ASCII version.
  bool showOriginal = false;

  bool playing = false;
  int _playRun = 0;

  ui.Image? preview;
  final thumbnails = <String, List<ui.Image?>>{};

  String projectName = 'Untitled';
  bool dirty = false;
  int loading = 0;

  double? progress;
  String stage = '';
  CancelToken? _cancel;
  RenderedVideo? rendered;
  SavedFile? saved;
  String? message;

  /// The encoder and thread count, for the status bar.
  String engine = 'DETECTING ENGINE';
  bool _engineAsked = false;

  final _composer = OverlayComposer();
  final _atlases = <String, GlyphAtlas>{};
  TimelineFrame? _decoded;
  String _decodedKey = '';

  bool _disposed = false;
  bool _painting = false;
  bool _repaintWanted = false;

  /// Changes when the project is replaced, so late results are dropped.
  int _session = 0;

  bool get rendering => progress != null;
  bool get hasMedia => !project.isEmpty;
  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;

  Clip? get selectedClip => switch (selection) {
    ClipSelection(:final id) => project.clip(id),
    _ => null,
  };

  Layer? get selectedLayer => switch (selection) {
    LayerSelection(:final id) => project.layer(id),
    _ => null,
  };

  Duration get frameTime => Duration(microseconds: 1000000 ~/ project.fps);

  // ── Bringing things in ──────────────────────────────────────────────

  Future<void> addMedia() async {
    if (rendering) return;
    final files = await FilePicker.pickFiles(
      type: videoSupported ? FileType.custom : FileType.image,
      allowedExtensions: videoSupported
          ? [..._videoTypes, ..._imageTypes]
          : null,
      dialogTitle: 'Add videos and pictures',
    );
    for (final file in files) {
      await _guard(() async => _addFile(await pickedPath(file), file.name));
    }
  }

  // ── Splitting sound off ─────────────────────────────────────────────

  /// The clip whose sound SPLIT and SAVE act on: the selected one, else the one
  /// under the playhead. Null if it has no sound.
  Clip? get soundClip {
    final clip = selectedClip ?? project.clipAt(position)?.clip;
    return clip != null && clip.hasAudio ? clip : null;
  }

  /// Moves a clip's sound onto the music track, in the same place, where it can
  /// be trimmed, moved and muted apart from the picture. It takes the place of
  /// any music already there.
  void splitSound() {
    final clip = soundClip;
    if (clip == null || rendering) return;
    final start = project.placed.firstWhere((p) => p.clip.id == clip.id).at;
    edit(
      (p) => p.copyWith(
        clips: [
          for (final c in p.clips)
            c.id == clip.id ? c.copyWith(muted: true) : c,
        ],
        music: Music(
          path: clip.path,
          name: '${clip.name} (sound)',
          sourceDuration: clip.sourceDuration,
          trimStart: clip.trimStart,
          trimEnd: clip.trimEnd,
          at: start,
          volume: clip.volume > 1.5 ? 1.5 : clip.volume,
          fadeOut: clip.fadeOut,
          speed: clip.speed,
        ),
      ),
    );
    selection = const MusicSelection();
    panel = Panel.audio;
    message = 'The sound of "${clip.name}" is now on the music track.';
    _notify();
  }

  /// Saves a clip's sound, as it plays in the edit, as a file of its own.
  Future<void> saveSoundFile() async {
    final clip = soundClip;
    if (clip == null || rendering) return;
    pause();
    try {
      final dot = clip.name.lastIndexOf('.');
      final name = dot > 0 ? clip.name.substring(0, dot) : clip.name;
      final file = await saveSound(clip, '$name.mp3');
      if (file != null) {
        message = file.message;
        _announce(SavedKind.sound, file);
      }
    } catch (error) {
      message = _describe(error, 'The sound could not be saved.');
    }
    _notify();
  }

  // ── Telling what was saved ──────────────────────────────────────────

  /// Something was just written to disk; the screen says so.
  SavedNotice? notice;
  var _notices = 0;

  void _announce(SavedKind kind, SavedFile file, [String detail = '']) {
    notice = (
      kind: kind,
      path: file.path,
      detail: detail,
      serial: ++_notices,
    );
  }

  void dismissNotice() {
    if (notice == null) return;
    notice = null;
    _notify();
  }

  /// Plays or shows what the notice is about.
  Future<void> openNotice({bool inFolder = false}) async {
    final path = notice?.path;
    if (path == null) return;
    try {
      await openSaved(path, inFolder: inFolder);
    } catch (error) {
      message = _describe(error, 'The file could not be opened.');
      _notify();
    }
  }

  // ── Style ───────────────────────────────────────────────────────────

  void openStylePicker() {
    if (rendering || project.isEmpty) return;
    pause();
    pickingStyle = true;
    _notify();
    _makeStyleThumbnails();
  }

  void closeStylePicker() {
    pickingStyle = false;
    _styleChosen = true;
    _notify();
  }

  void chooseStyle(VideoStyle style) {
    if (!style.ready) return;
    closeStylePicker();
    if (style != project.style) edit((p) => p.copyWith(style: style));
  }

  void updateComic(ComicSettings settings) =>
      edit((p) => p.copyWith(comic: settings), merge: 'comic');

  void updateRetro(RetroSettings settings) =>
      edit((p) => p.copyWith(retro: settings), merge: 'retro');

  void updateCyber(CyberSettings settings) =>
      edit((p) => p.copyWith(cyber: settings), merge: 'cyber');

  Future<void> _makeStyleThumbnails() async {
    final p = project;
    final session = _session;
    final first = p.clips.firstOrNull;
    if (first == null) return;
    final full = p.frameSize;
    final size = fitSize(full.width, full.height, 480);
    final scale = size.width / full.width;
    try {
      // A third of the way in, past any fade or black first frame.
      final frame = await frameAt(
        p,
        first.length * (1 / 3),
        scaledSizes(scale),
      );
      if (frame == null) return;
      final at = _scaled(frame.at, scale);
      final settings = p.settings.copyWith(columns: 80);
      // Read as the preview reads it, so a card shows what picking it gives.
      DepthMap? depth;
      if (DepthReader.available) {
        try {
          depth = await (await DepthReader.shared()).read(frame.source);
        } catch (error) {
          debugPrint('$error'); // The cards are painted without it.
        }
      }
      if (session != _session || _disposed) return;
      final pictures = {
        VideoStyle.ascii: composeFrame(
          frame.source,
          at,
          size.width,
          size.height,
          settings,
          await _atlasFor(size.width, settings),
          const [],
          Int32List(0),
        ),
        for (final (style, look) in <(VideoStyle, LookSettings)>[
          (VideoStyle.comic, p.comic),
          (VideoStyle.retro, p.retro),
          (VideoStyle.cyberpunk, p.cyber),
        ])
          style: paintedFrame(
            frame.source,
            at,
            look.painter(size.width, size.height),
            const [],
            stickerPixels,
            0,
            const [],
            Int32List(0),
            depth: look.usesDepth ? depth : null,
          ),
      };
      for (final entry in pictures.entries) {
        final image = await toUiImage(entry.value);
        if (session != _session || _disposed) return image.dispose();
        styleThumbnails[entry.key]?.dispose();
        styleThumbnails[entry.key] = image;
      }
      _notify();
    } on MediaException {
      // The cards work without pictures.
    }
  }

  // ── Uploaded add-ons ────────────────────────────────────────────────

  Future<void> _loadLibrary() async {
    try {
      await library.load();
    } catch (error) {
      debugPrint('$error');
      return;
    }
    // Over a copy: an upload may arrive while these are being read.
    for (final asset in [...library.items]) {
      if (_disposed) return;
      if (addonThumbnails.containsKey(asset.file)) continue;
      await _loadAddonThumbnail(asset);
    }
    _notify();
  }

  Future<void> uploadAddons() async {
    if (rendering || !library.supported) return;
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: _addonTypes,
      dialogTitle: 'Upload add-ons',
    );
    for (final file in files) {
      await _guard(() async => addUpload(await pickedPath(file), file.name));
    }
  }

  Future<void> addUpload(String path, String name) async {
    final asset = await library.add(path, name);
    await _loadAddonThumbnail(asset);
    message = 'Added "${asset.name}" to your add-ons.';
    _notify();
  }

  Future<void> _loadAddonThumbnail(AddonAsset asset) async {
    try {
      final size = fitSize(asset.width, asset.height, 128);
      final image = await toUiImage(
        await videoFrameAt(
          asset.file,
          asset.length * 0.5,
          total: asset.length,
          width: size.width,
          height: size.height,
        ),
      );
      if (_disposed) return image.dispose();
      addonThumbnails[asset.file]?.dispose();
      addonThumbnails[asset.file] = image;
    } catch (error) {
      debugPrint('$error'); // The card shows the name alone.
    }
  }

  /// Puts an uploaded add-on on screen at the playhead.
  void placeAddon(AddonAsset asset, {Duration? length, ui.Offset? at}) => addLayer(
    (id, time) => MediaLayer(
      id: id,
      file: asset.file,
      name: asset.name,
      sourceWidth: asset.width,
      sourceHeight: asset.height,
      mediaLength: asset.length,
      blend: asset.blend,
      at: time,
      length: length ?? asset.length,
      x: at?.dx ?? 0.5,
      y: at?.dy ?? 0.5,
    ),
  );

  /// Takes an add-on out of the library and out of this edit.
  Future<void> removeUpload(AddonAsset asset) async {
    if (rendering) return;
    Project without(Project p) =>
        p.layers.any((l) => l is MediaLayer && l.file == asset.file)
        ? p.copyWith(
            layers: [
              for (final l in p.layers)
                if (l is! MediaLayer || l.file != asset.file) l,
            ],
          )
        : p;
    edit(without);
    // Undo must not bring back an add-on whose file is gone.
    for (final history in [_undo, _redo]) {
      for (var i = 0; i < history.length; i++) {
        history[i] = without(history[i]);
      }
    }
    await _guard(() => library.remove(asset));
    addonThumbnails.remove(asset.file)?.dispose();
    _notify();
  }

  /// Decodes the add-ons of [p] that are wanted, before they are drawn.
  Future<void> _readyAddons(Project p, {Duration? time}) async {
    for (final layer in p.layers) {
      if (layer is MediaLayer && (time == null || layer.isShownAt(time))) {
        await library.frames(layer, p.fps);
      }
    }
  }

  List<Sticker> _stickers(Project p, Duration time, double sx, double sy) =>
      stickersAt(
        p.layers,
        time,
        output: p.frameSize,
        sx: sx,
        sy: sy,
        fps: p.fps,
        framesFor: (layer) => library.ready(layer, p.fps),
      );

  /// Opens a file named on the command line ("Open with").
  Future<void> openPath(String path) => _guard(() async {
    final name = path.split(RegExp(r'[\\/]')).last;
    if (_extension(name) == projectType) {
      await _openProject(path, name);
    } else {
      await _addFile(path, name);
    }
  });

  Future<void> _addFile(String path, String name) async {
    final Clip clip;
    final session = _session;
    if (_imageTypes.contains(_extension(name))) {
      final picture = await still(path);
      clip = Clip.image(
        id: project.nextId,
        path: path,
        name: name,
        width: picture.width,
        height: picture.height,
      );
    } else {
      final info = await probeVideo(path);
      askEngine();
      final length = project.short && info.duration > shortLimit
          ? shortLimit
          : info.duration;
      clip = Clip(
        id: project.nextId,
        path: path,
        name: name,
        isImage: false,
        width: info.width,
        height: info.height,
        sourceDuration: info.duration,
        hasAudio: info.hasAudio,
        trimStart: Duration.zero,
        trimEnd: length,
      );
    }
    if (session != _session) return;
    _append(clip);
  }

  /// A plain black card, for titles and add-ons on their own.
  void addBlank() {
    if (rendering) return;
    _append(
      Clip.image(
        id: project.nextId,
        path: blankPath,
        name: 'Blank',
        width: 1280,
        height: 720,
      ),
    );
  }

  void _append(Clip clip) {
    final start = project.timelineLength;
    // The first footage of a new project asks which style it is for.
    final ask = project.isEmpty && !_styleChosen;
    edit((p) => p.copyWith(clips: [...p.clips, clip]));
    selection = ClipSelection(clip.id);
    if (panel == Panel.media) panel = Panel.edit;
    if (start < project.outputLength) seek(start);
    _loadThumbnails(clip);
    if (ask && !pickingStyle) {
      openStylePicker();
    } else if (pickingStyle) {
      _makeStyleThumbnails();
    }
    _notify();
  }

  Future<void> addMusic() async {
    if (rendering) return;
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: _musicTypes,
      dialogTitle: 'Add music',
    );
    if (file == null) return;
    await _guard(() async {
      await addMusicPath(await pickedPath(file), file.name);
    });
  }

  Future<void> addMusicPath(String path, String name) async {
    final duration = await probeAudio(path);
    edit(
      (p) => p.copyWith(
        music: Music(
          path: path,
          name: name,
          sourceDuration: duration,
          trimStart: Duration.zero,
          trimEnd: duration,
        ),
      ),
    );
    selection = const MusicSelection();
    _notify();
  }

  Future<void> _guard(Future<void> Function() work) async {
    loading++;
    _notify();
    try {
      await work();
    } catch (error) {
      message = _describe(error, 'That file could not be opened.');
    } finally {
      loading--;
      _notify();
    }
  }

  Future<void> _loadThumbnails(Clip clip) async {
    if (thumbnails.containsKey(clip.path)) return;
    final session = _session;
    final count = clip.isImage ? 1 : thumbnailCount;
    final list = thumbnails[clip.path] = List<ui.Image?>.filled(count, null);
    final size = fitSize(clip.width, clip.height, 128);
    await Future.wait([
      for (var i = 0; i < count; i++)
        () async {
          try {
            final frame = clip.isImage
                ? shrink(await still(clip.path), size.width, size.height)
                : await videoFrameAt(
                    clip.path,
                    clip.sourceDuration * ((i + 0.5) / count),
                    total: clip.sourceDuration,
                    width: size.width,
                    height: size.height,
                  );
            final image = await toUiImage(frame);
            if (session != _session) return image.dispose();
            list[i] = image;
            _notify();
          } on MediaException {
            // Thumbnails are a nicety; editing works without them.
          }
        }(),
    ]);
  }

  // ── Editing ─────────────────────────────────────────────────────────

  /// Applies a change that can be undone. Changes with the same [merge] key
  /// close together, such as a slider being dragged, undo as one.
  void edit(Project Function(Project project) change, {String? merge}) {
    if (rendering) return;
    final next = change(project);
    if (identical(next, project)) return;
    final now = DateTime.now();
    final joined =
        merge != null &&
        merge == _mergeKey &&
        now.difference(_mergeAt) < const Duration(milliseconds: 800);
    if (!joined) {
      _undo.add(project);
      if (_undo.length > 100) _undo.removeAt(0);
    }
    _mergeKey = merge;
    _mergeAt = now;
    _redo.clear();
    // Style changes can show up while the edit keeps playing.
    final styleOnly =
        identical(next.clips, project.clips) &&
        identical(next.music, project.music) &&
        identical(next.layers, project.layers) &&
        next.style == project.style &&
        next.resolution == project.resolution &&
        next.fps == project.fps &&
        next.aspect == project.aspect &&
        next.short == project.short;
    if (!styleOnly) pause();
    project = next;
    _changed();
  }

  void undo() => _step(_undo, _redo);

  void redo() => _step(_redo, _undo);

  void _step(List<Project> from, List<Project> to) {
    if (rendering || from.isEmpty) return;
    pause();
    to.add(project);
    project = from.removeLast();
    _mergeKey = null;
    for (final clip in project.clips) {
      _loadThumbnails(clip);
    }
    _changed();
  }

  void _changed() {
    dirty = true;
    _discardResult();
    if (position > project.outputLength) position = project.outputLength;
    final gone = switch (selection) {
      ClipSelection(:final id) => project.clip(id) == null,
      LayerSelection(:final id) => project.layer(id) == null,
      MusicSelection() => project.music == null,
      null => false,
    };
    if (gone) selection = null;
    _notify();
    _paint();
  }

  /// A rendered video no longer matches once any choice changes.
  void _discardResult() {
    if (rendered case final video?) discard(video);
    rendered = null;
    saved = null;
    message = null;
  }

  /// A change of look.
  void update(AsciiSettings settings) =>
      edit((p) => p.copyWith(settings: settings), merge: 'settings');

  void changeClip(Clip next, {String? merge}) =>
      edit((p) => p.replaceClip(next), merge: merge);

  void changeLayer(Layer next, {String? merge}) =>
      edit((p) => p.replaceLayer(next), merge: merge);

  void changeMusic(Music next, {String? merge}) =>
      edit((p) => p.copyWith(music: next), merge: merge);

  /// Moves a clip's start or end within its source.
  void trimClip(int id, {Duration? start, Duration? end, String? merge}) {
    final clip = project.clip(id);
    if (clip == null) return;
    final least = const Duration(milliseconds: 200) * clip.speed;
    var from = start ?? clip.trimStart;
    var to = end ?? clip.trimEnd;
    if (start != null) {
      if (from > to - least) from = to - least;
      if (from < Duration.zero) from = Duration.zero;
    }
    if (end != null) {
      if (to < from + least) to = from + least;
      if (to > clip.sourceDuration) to = clip.sourceDuration;
    }
    changeClip(clip.copyWith(trimStart: from, trimEnd: to), merge: merge);
  }

  void split() {
    final before = project;
    edit((p) => p.splitAt(position));
    if (identical(before, project)) {
      message = 'Move the playhead inside a clip to split it.';
    } else if (project.clipAt(position) case final entry?) {
      selection = ClipSelection(entry.clip.id);
    }
    _notify();
  }

  void deleteSelected() {
    switch (selection) {
      case ClipSelection(:final id):
        edit(
          (p) => p.copyWith(
            clips: [
              for (final c in p.clips)
                if (c.id != id) c,
            ],
          ),
        );
      case LayerSelection(:final id):
        edit(
          (p) => p.copyWith(
            layers: [
              for (final l in p.layers)
                if (l.id != id) l,
            ],
          ),
        );
      case MusicSelection():
        edit((p) => p.copyWith(removeMusic: true));
      case null:
        break;
    }
  }

  void duplicateSelected() {
    final id = project.nextId;
    if (selectedClip case final clip?) {
      final at = project.clips.indexOf(clip) + 1;
      edit(
        (p) => p.copyWith(
          clips: [...p.clips]..insert(at, clip.copyWith(id: id)),
        ),
      );
      select(ClipSelection(id));
    } else if (selectedLayer case final layer?) {
      edit(
        (p) => p.copyWith(
          layers: [
            ...p.layers,
            layer.change(
              id: id,
              x: (layer.x + 0.05).clamp(0.0, 1.0),
              y: (layer.y + 0.05).clamp(0.0, 1.0),
            ),
          ],
        ),
      );
      select(LayerSelection(id));
    }
  }

  void select(Selection? next) {
    selection = next;
    panel = switch (next) {
      ClipSelection() => Panel.edit,
      LayerSelection(:final id) =>
        project.layer(id) is TextLayer ? Panel.text : Panel.addons,
      MusicSelection() => Panel.audio,
      null => panel,
    };
    _notify();
  }

  void showPanel(Panel next) {
    panel = next;
    _notify();
  }

  /// Places a new layer at the playhead.
  void addLayer(Layer Function(int id, Duration at) build) {
    if (rendering) return;
    if (project.isEmpty) {
      message = 'Add a video, picture or blank card first.';
      _notify();
      return;
    }
    // Keep it on screen even when the playhead is at the very end.
    var at = position;
    final latest = project.outputLength - const Duration(seconds: 1);
    if (at > latest) at = latest;
    if (at < Duration.zero) at = Duration.zero;
    final layer = build(project.nextId, at);
    edit((p) => p.copyWith(layers: [...p.layers, layer]));
    selection = LayerSelection(layer.id);
    // Jump a little way in, past the entrance, so it can be placed.
    final shown = layer.at + const Duration(milliseconds: 900);
    if (position == at || !layer.isShownAt(position)) {
      seek(shown < layer.end ? shown : layer.at);
    }
    _notify();
  }

  // ── Looking at it ───────────────────────────────────────────────────

  void seek(Duration time) {
    pause();
    var next = time < Duration.zero ? Duration.zero : time;
    if (next > project.outputLength) next = project.outputLength;
    position = next;
    _notify();
    _paint();
  }

  void setShowOriginal(bool value) {
    final resume = playing;
    pause();
    showOriginal = value;
    _notify();
    _paint();
    if (resume) togglePlay();
  }

  void askEngine() {
    if (_engineAsked) return;
    _engineAsked = true;
    describeEngine().then((label) {
      engine = label;
      _notify();
    });
  }

  Future<GlyphAtlas> _atlasFor(int width, AsciiSettings settings) async {
    final cell = cellWidthFor(width, settings.columns);
    final key = '$cell|${settings.characters}';
    final cached = _atlases[key];
    if (cached != null) return cached;
    if (_atlases.length > 40) _atlases.clear();
    return _atlases[key] = await buildGlyphAtlas(settings.characters, cell);
  }

  /// How much smaller than the export the preview is drawn.
  double _previewScale(Project p, bool original, bool live) {
    if (!live || original || p.look == null) return 1;
    final size = p.frameSize;
    final longer = size.width > size.height ? size.width : size.height;
    return longer <= _livePreview ? 1 : _livePreview / longer;
  }

  SizeFor _sizesFor(Project p, bool original, {bool live = false}) {
    if (original) return fullSizes(960);
    if (p.look != null) return scaledSizes(_previewScale(p, original, live));
    return cellSizes(cellWidthFor(p.frameSize.width, p.settings.columns));
  }

  final _depth = DepthFeed();

  Painter _painterFor(LookSettings look, int width, int height) {
    final kept = _painter;
    if (kept != null &&
        identical(kept.settings, look) &&
        kept.width == width &&
        kept.height == height) {
      return kept;
    }
    return _painter = look.painter(width, height);
  }

  /// The size a preview picture of [p] is drawn at.
  ({int width, int height}) _pictureSize(Project p, bool original, bool live) {
    final full = p.frameSize;
    final scale = _previewScale(p, original, live);
    if (scale == 1) return full;
    final longer = full.width > full.height ? full.width : full.height;
    return fitSize(full.width, full.height, longer * scale ~/ 1);
  }

  /// Threads that draw [p] as it plays, or null where there are none.
  Future<LiveRenderer?> _liveRenderer(Project p) async {
    final size = _pictureSize(p, false, true);
    await _composer.prepare(p.layers, size.width, size.height);
    return startLiveRenderer(
      width: size.width,
      height: size.height,
      settings: p.settings,
      atlas: await _atlasFor(size.width, p.settings),
      sprites: _composer.sprites,
      look: p.look,
    );
  }

  /// A finished preview picture: footage, style and everything on top. [live]
  /// is for playback, where keeping up matters more than every pixel, and [on]
  /// draws it on another thread.
  Future<RawFrame> _picture(
    TimelineFrame frame,
    bool original, {
    bool live = false,
    LiveRenderer? on,
  }) async {
    final p = project;
    final full = p.frameSize;
    final size = _pictureSize(p, original, live);
    final at = _scaled(frame.at, size.width / full.width);
    final placed = (
      time: frame.time,
      source: frame.source,
      at: at,
      clip: frame.clip,
    );
    final look = original ? null : p.look;

    await _composer.prepare(p.layers, size.width, size.height);
    final overlay = _composer.frame(
      p.layers,
      frame.time,
      size.width,
      size.height,
      look != null ? 0xFF000000 : p.settings.background,
      style: original ? VideoStyle.ascii : p.style,
      lights: (p.cyber.look.left, p.cyber.look.right),
    );
    await _readyAddons(p, time: frame.time);

    if (original) {
      final picture = placeOriginal(frame.source, at, size.width, size.height);
      for (final sticker in _stickers(
        p,
        frame.time,
        size.width / full.width,
        size.height / full.height,
      )) {
        stick(picture, stickerPixels(sticker), sticker);
      }
      drawOverlay(picture, _composer.sprites, overlay);
      return picture;
    }
    if (look != null) {
      DepthMap? depth;
      if (look.usesDepth && DepthReader.available) {
        final still = p.clips.any((c) => c.id == frame.clip && c.isImage);
        depth = live
            ? await _depth.latest(frame, still: still)
            : await _depth.of(frame, still: still, steady: false);
      }
      final stickers = _stickers(
        p,
        frame.time,
        size.width / full.width,
        size.height / full.height,
      );
      if (on != null) {
        on.update(
          settings: p.settings,
          atlas: await _atlasFor(size.width, p.settings),
          look: look,
        );
        return on.render(
          placed,
          overlay,
          stickers: stickers,
          beat: beatAt(frame.time),
          depth: depth,
        );
      }
      return paintedFrame(
        frame.source,
        at,
        _painterFor(look, size.width, size.height),
        stickers,
        stickerPixels,
        beatAt(frame.time),
        _composer.sprites,
        overlay,
        depth: depth,
      );
    }
    final atlas = await _atlasFor(size.width, p.settings);
    if (on != null) {
      on.update(settings: p.settings, atlas: atlas);
      return on.render(
        placed,
        overlay,
        stickers: _stickers(
          p,
          frame.time,
          1 / atlas.cellWidth,
          1 / atlas.cellHeight,
        ),
      );
    }
    return composeFrame(
      frame.source,
      at,
      size.width,
      size.height,
      p.settings,
      atlas,
      _composer.sprites,
      overlay,
      stickers: _stickers(
        p,
        frame.time,
        1 / atlas.cellWidth,
        1 / atlas.cellHeight,
      ),
      read: stickerPixels,
    );
  }

  /// The decoded picture at the playhead. Only decodes again when something
  /// other than the look or the layers has changed.
  Future<TimelineFrame?> _frameAtPlayhead(Project p, bool original) async {
    var time = position;
    final last = p.outputLength - frameTime;
    if (time > last) time = last;
    if (time < Duration.zero) time = Duration.zero;
    final entry = p.clipAt(time);
    if (entry == null) return null;
    // Holding pictures on twos, show the one the export will show.
    if (p.onTwos && !original) {
      final held = Duration(microseconds: (twosAt(time) * 1e6 / 12).round());
      if (held >= entry.at) time = held;
    }
    final sizes = _sizesFor(p, original);
    final key =
        '${identityHashCode(p.clips)}|${time.inMicroseconds}|${p.frameSize}|'
        '${sizes(1000, 1000)}';
    final cached = _decoded;
    if (cached != null && key == _decodedKey) return cached;
    final frame = await frameAt(p, time, sizes);
    _decodedKey = key;
    return _decoded = frame;
  }

  /// Redraws the preview. Requests made while busy collapse into one.
  Future<void> _paint() async {
    _repaintWanted = true;
    if (_painting || playing || rendering) return;
    _painting = true;
    try {
      while (_repaintWanted && !playing && !rendering && !_disposed) {
        _repaintWanted = false;
        final session = _session;
        final frame = await _frameAtPlayhead(project, showOriginal);
        if (frame == null) {
          preview?.dispose();
          preview = null;
          _notify();
          continue;
        }
        final image = await toUiImage(await _picture(frame, showOriginal));
        // Playback draws its own frames.
        if (session != _session || playing || _disposed) {
          image.dispose();
          continue;
        }
        preview?.dispose();
        preview = image;
        _notify();
      }
    } catch (error) {
      message = _describe(error, 'Could not preview this position.');
      _notify();
    } finally {
      _painting = false;
    }
  }

  void togglePlay() => playing ? pause() : _play();

  void pause() {
    if (!playing) return;
    _playRun++;
    playing = false;
    _notify();
    _paint();
  }

  /// Plays the edit from the playhead, keeping time with its sound.
  Future<void> _play() async {
    if (project.isEmpty || rendering) return;
    // At the end, start over.
    if (position >= project.outputLength - frameTime * 2) {
      position = Duration.zero;
    }
    final run = ++_playRun;
    playing = true;
    _notify();

    final playingProject = project;
    final original = showOriginal;
    final step = frameTime;
    final first = (position.inMicroseconds * playingProject.fps / 1e6).round();
    final sound = _soundFor(playingProject, position);
    Sound? started;
    LiveRenderer? renderer;
    // Pictures being drawn ahead of the moment they are shown.
    final coming =
        Queue<({Duration time, Duration due, Future<ui.Image>? picture})>();
    final clock = Stopwatch();

    // Shows the oldest of them when its moment comes. The clock and the sound
    // start with the first, so neither runs ahead while it is being drawn.
    Future<void> showNext() async {
      final next = coming.removeFirst();
      final image = await next.picture;
      if (!clock.isRunning) {
        started = await sound;
        if (run != _playRun) return image?.dispose();
        started?.start();
        clock.start();
      }
      final wait = next.due - clock.elapsed;
      if (wait > Duration.zero) await Future<void>.delayed(wait);
      if (run != _playRun) return image?.dispose();
      if (image != null) {
        preview?.dispose();
        preview = image;
      }
      position = next.time;
      _notify();
    }

    try {
      var index = 0;
      var skipped = 0;
      int? shownClip;
      int? shownPicture;
      // Decode add-ons now, so none of them stalls the picture later.
      await _readyAddons(playingProject);
      if (!original) renderer = await _liveRenderer(playingProject);
      final ahead = renderer?.size ?? 0;
      final frames = timelineFrames(
        playingProject,
        first: first,
        sizeFor: _sizesFor(playingProject, original, live: true),
      );
      await for (final frame in frames) {
        if (run != _playRun) break;
        // On twos several frames share a picture. If the first was dropped to
        // keep up, the next is drawn in its place.
        final picture = project.onTwos && !original
            ? twosAt(frame.time)
            : first + index;
        final held = picture == shownPicture && frame.clip == shownClip;
        final due = step * index++;
        if (!held) {
          // Drop frames to stay with the sound, but never freeze the picture.
          if (clock.elapsed - due > step && skipped < 5) {
            skipped++;
            continue;
          }
          skipped = 0;
          shownClip = frame.clip;
          shownPicture = picture;
        }
        coming.add((
          time: frame.time,
          due: due,
          picture: held
              ? null
              : (_picture(
                  frame,
                  original,
                  live: true,
                  on: renderer,
                ).then(toUiImage)..ignore()),
        ));
        while (coming.length > ahead && run == _playRun) {
          await showNext();
        }
      }
      while (coming.isNotEmpty && run == _playRun) {
        await showNext();
      }
    } catch (error) {
      message = _describe(error, 'The edit could not be played.');
    } finally {
      for (final left in coming) {
        left.picture?.then((image) => image.dispose()).ignore();
      }
      renderer?.close();
      sound.then((s) => s?.stop());
      if (run == _playRun) pause();
    }
  }

  Future<Sound?> _soundFor(Project p, Duration from) async {
    try {
      return await soundFor(p, from);
    } catch (error) {
      debugPrint('$error'); // The picture still plays.
      return null;
    }
  }

  // ── Sending it out ──────────────────────────────────────────────────

  /// Renders the edit if needed, then asks where to put it.
  Future<void> export() async {
    if (rendering || project.isEmpty) return;
    if (!videoSupported) return exportFrame();
    pause();
    if (rendered == null) await render();
    final video = rendered;
    if (video == null) return;
    try {
      final file = await saveRendered(video, '$projectName.mp4');
      if (file != null) {
        saved = file;
        message = file.message;
        final size = project.frameSize;
        _announce(
          SavedKind.video,
          file,
          '${size.width}×${size.height} · ${project.fps} FPS · '
              '${(video.frames / project.fps).toStringAsFixed(1)} s',
        );
      } else {
        message = 'Rendered. Press SAVE MP4 to choose where it goes.';
      }
    } catch (error) {
      message = _describe(error, 'The file could not be saved.');
    }
    _notify();
  }

  /// Renders the whole edit to a temporary file, ready to be saved.
  Future<void> render() async {
    if (rendering || project.isEmpty) return;
    final token = _cancel = CancelToken();
    final session = _session;
    final p = project;
    askEngine();
    message = null;
    saved = null;
    progress = 0;
    stage = 'Preparing';
    _notify();
    final clock = Stopwatch()..start();
    try {
      final size = p.frameSize;
      final painted = p.look != null;
      // Its own composer, so the preview cannot disturb the sprites.
      final composer = OverlayComposer();
      await composer.prepare(p.layers, size.width, size.height);
      final atlas = await _atlasFor(size.width, p.settings);
      stage = 'Reading add-ons';
      _notify();
      await _readyAddons(p);
      token.throwIfCancelled();
      final video = await renderVideo(
        p,
        frames: timelineFrames(
          p,
          first: 0,
          sizeFor: painted ? scaledSizes(1) : cellSizes(atlas.cellWidth),
        ),
        atlas: atlas,
        sprites: composer.sprites,
        overlayAt: (time) => composer.frame(
          p.layers,
          time,
          size.width,
          size.height,
          painted ? 0xFF000000 : p.settings.background,
          style: p.style,
          lights: (p.cyber.look.left, p.cyber.look.right),
        ),
        stickersAt: (time) => _stickers(
          p,
          time,
          painted ? 1 : 1 / atlas.cellWidth,
          painted ? 1 : 1 / atlas.cellHeight,
        ),
        onProgress: (fraction, label) {
          progress = fraction;
          stage = label;
          _notify();
        },
        cancel: token,
      );
      if (session != _session) return discard(video);
      rendered = video;
      final seconds = (clock.elapsedMilliseconds / 1000).toStringAsFixed(1);
      message = 'Rendered ${video.frames} frames in $seconds s.';
    } on RenderCancelled {
      message = 'Export cancelled.';
    } catch (error) {
      message = _describe(error, 'The video could not be generated.');
    } finally {
      progress = null;
      _notify();
      _paint();
    }
  }

  void cancel() => _cancel?.isCancelled = true;

  /// The picture under the playhead as a PNG.
  Future<void> exportFrame() async {
    if (rendering || project.isEmpty) return;
    pause();
    try {
      final frame = await _frameAtPlayhead(project, showOriginal);
      if (frame == null) return;
      final picture = await _picture(frame, showOriginal);
      final png = await encodePng(picture);
      final file = await saveBytes(png, '$projectName.png', 'image/png');
      if (file != null) {
        saved = file;
        message = file.message;
        _announce(
          SavedKind.picture,
          file,
          '${picture.width}×${picture.height} PNG',
        );
      }
    } catch (error) {
      message = _describe(error, 'The picture could not be saved.');
    }
    _notify();
  }

  Future<void> saveProject() async {
    if (rendering || project.isEmpty) return;
    pause();
    try {
      if (!videoSupported) {
        throw const MediaException('Saving projects needs the desktop app.');
      }
      final bytes = utf8.encode(jsonEncode(project.toJson()));
      final file = await saveBytes(
        bytes,
        '$projectName.$projectType',
        'application/json',
      );
      if (file != null) {
        if (file.path case final path?) projectName = _nameOf(path);
        dirty = false;
        message = file.message;
        _announce(SavedKind.project, file);
      }
    } catch (error) {
      message = _describe(error, 'The project could not be saved.');
    }
    _notify();
  }

  Future<void> openProject() async {
    if (rendering) return;
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: [projectType],
      dialogTitle: 'Open project',
    );
    if (file == null) return;
    await _guard(() async => _openProject(await pickedPath(file), file.name));
  }

  Future<void> _openProject(String path, String name) async {
    final Project loaded;
    try {
      loaded = Project.fromJson(
        jsonDecode(utf8.decode(await readPath(path))) as Map<String, dynamic>,
      );
    } on MediaException {
      rethrow;
    } catch (_) {
      throw const MediaException('That is not an ASCII Studio project.');
    }
    bool present(String p) => p == blankPath || pathExists(p);
    final music = loaded.music;
    bool kept(Layer l) => l is! MediaLayer || present(l.file);
    final lost = [
      for (final c in loaded.clips)
        if (!present(c.path)) c.name,
      if (music != null && !present(music.path)) music.name,
      for (final l in loaded.layers)
        if (!kept(l)) l.title,
    ];
    newProject();
    _styleChosen = true;
    project = loaded.copyWith(
      clips: [
        for (final c in loaded.clips)
          if (present(c.path)) c,
      ],
      layers: loaded.layers.where(kept).toList(),
      removeMusic: music != null && !present(music.path),
    );
    projectName = _nameOf(name);
    for (final clip in project.clips) {
      _loadThumbnails(clip);
    }
    if (project.clips.any((c) => !c.isImage)) askEngine();
    if (lost.isNotEmpty) {
      message = 'Missing and left out: ${lost.join(', ')}';
    }
    _notify();
    _paint();
  }

  void newProject() {
    pause();
    _cancel?.isCancelled = true;
    _session++;
    _discardResult();
    project = Project(
      settings: project.settings,
      comic: project.comic,
      retro: project.retro,
      cyber: project.cyber,
    );
    pickingStyle = false;
    notice = null;
    _styleChosen = false;
    _undo.clear();
    _redo.clear();
    selection = null;
    panel = Panel.media;
    position = Duration.zero;
    projectName = 'Untitled';
    dirty = false;
    _decoded = null;
    _releaseImages();
    _notify();
  }

  Future<void> openFile() => _showSaved(inFolder: false);

  Future<void> showInFolder() => _showSaved(inFolder: true);

  Future<void> _showSaved({required bool inFolder}) async {
    final path = saved?.path;
    if (path == null) return;
    try {
      await openSaved(path, inFolder: inFolder);
    } catch (error) {
      message = _describe(error, 'The file could not be opened.');
      _notify();
    }
  }

  void _releaseImages() {
    preview?.dispose();
    preview = null;
    for (final list in thumbnails.values) {
      for (final image in list) {
        image?.dispose();
      }
    }
    thumbnails.clear();
    for (final image in styleThumbnails.values) {
      image.dispose();
    }
    styleThumbnails.clear();
  }

  String _describe(Object error, String fallback) {
    debugPrint('$error');
    return error is MediaException ? error.message : fallback;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _playRun++;
    playing = false;
    _session++;
    _cancel?.isCancelled = true;
    if (rendered case final video?) discard(video);
    _releaseImages();
    for (final image in addonThumbnails.values) {
      image.dispose();
    }
    addonThumbnails.clear();
    library.close();
    super.dispose();
  }
}

/// Where a clip sits on a preview [scale] times the size of the export.
Placement _scaled(Placement at, double scale) => scale == 1
    ? at
    : (
        left: at.left * scale,
        top: at.top * scale,
        width: at.width * scale,
        height: at.height * scale,
        opacity: at.opacity,
      );

String _extension(String name) => name.split('.').last.toLowerCase();

String _nameOf(String path) {
  final file = path.split(RegExp(r'[\\/]')).last;
  final dot = file.lastIndexOf('.');
  return dot > 0 ? file.substring(0, dot) : file;
}
