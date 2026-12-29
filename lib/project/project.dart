import 'dart:math';

import '../engine/ascii_settings.dart';
import '../engine/comic.dart';
import '../engine/cyber.dart';
import '../engine/look.dart';
import '../engine/retro.dart';

/// The edit itself: clips in order, one music track and the layers on top.
/// Everything is immutable, so undo is just keeping earlier values.

/// The look the whole edit is drawn in. Those not [ready] are still to come.
enum VideoStyle {
  ascii('ASCII', 'Your footage typed out in characters'),
  comic('COMIC POP', 'Sharp colour shapes, rim light, print dots'),
  retro('RETRO CONSOLE', 'Low-poly shading and console colour'),
  blocks('TOY BLOCKS', 'Blocky toy world', ready: false),
  cyberpunk('CYBERPUNK', 'Neon colour, glow and glitch'),
  clay('PAPER CLAY', 'Warm paper and clay', ready: false);

  const VideoStyle(this.label, this.about, {this.ready = true});

  final String label;
  final String about;
  final bool ready;
}

/// How an uploaded add-on's background is removed.
enum AddonBlend {
  normal('AS IS'),
  glow('NO BLACK'),
  green('NO GREEN'),
  white('NO WHITE');

  const AddonBlend(this.label);

  final String label;
}

enum ZoomMode { none, zoomIn, zoomOut, punch }

enum FitMode { fit, fill }

enum Aspect {
  auto('AUTO', 0, 0),
  wide('16:9', 16, 9),
  tall('9:16', 9, 16),
  square('1:1', 1, 1),
  portrait('4:5', 4, 5);

  const Aspect(this.label, this.across, this.down);

  final String label;
  final int across;
  final int down;
}

enum AddonKind {
  star('STAR TWINKLE'),
  fish('SWIMMING FISH'),
  butterfly('BUTTERFLY'),
  grass('MOVING GRASS'),
  flower('GROWING FLOWER'),
  heartPop('HEART POP'),
  heartBeat('HEARTBEAT'),
  smiley('SMILEY'),
  brokenHeart('BROKEN HEART'),
  rain('RAIN'),
  confetti('CONFETTI'),
  fireworks('FIREWORK');

  const AddonKind(this.label);

  final String label;
}

enum TextLook {
  plain('PLAIN'),
  outline('OUTLINE'),
  banner('ASCII BIG'),
  dots('DOTS'),
  boxed('BOXED'),
  terminal('TERMINAL'),
  tag('LABEL');

  const TextLook(this.label);

  final String label;
}

enum TextMotion {
  none('STILL'),
  fade('FADE'),
  type('TYPE'),
  spring('SPRING'),
  wave('WAVE');

  const TextMotion(this.label);

  final String label;
}

const shortLimit = Duration(seconds: 15);
const imageLength = Duration(seconds: 3);
const speeds = [0.25, 0.5, 1.0, 1.5, 2.0];

/// Longest a still picture can be stretched to.
const _longestImage = Duration(minutes: 10);

class Clip {
  const Clip({
    required this.id,
    required this.path,
    required this.name,
    required this.isImage,
    required this.width,
    required this.height,
    required this.sourceDuration,
    required this.hasAudio,
    required this.trimStart,
    required this.trimEnd,
    this.speed = 1,
    this.zoom = ZoomMode.none,
    this.zoomAmount = 1.3,
    this.fadeIn = 0,
    this.fadeOut = 0,
    this.volume = 1,
    this.muted = false,
    this.fit = FitMode.fit,
  });

  factory Clip.image({
    required int id,
    required String path,
    required String name,
    required int width,
    required int height,
  }) => Clip(
    id: id,
    path: path,
    name: name,
    isImage: true,
    width: width,
    height: height,
    sourceDuration: _longestImage,
    hasAudio: false,
    trimStart: Duration.zero,
    trimEnd: imageLength,
  );

  final int id;
  final String path;
  final String name;
  final bool isImage;
  final int width;
  final int height;
  final Duration sourceDuration;
  final bool hasAudio;

  /// The kept part of the source.
  final Duration trimStart;
  final Duration trimEnd;

  final double speed;
  final ZoomMode zoom;
  final double zoomAmount;

  /// Seconds.
  final double fadeIn;
  final double fadeOut;

  final double volume;
  final bool muted;
  final FitMode fit;

  /// Time this clip takes on the timeline.
  Duration get length => (trimEnd - trimStart) * (1 / speed);

  /// Source time shown [local] after the clip starts on the timeline.
  Duration sourceAt(Duration local) => trimStart + local * speed;

  /// Brightness at [local], after both fades.
  double opacityAt(Duration local) {
    final at = local.inMicroseconds / 1e6;
    final left = length.inMicroseconds / 1e6 - at;
    var opacity = 1.0;
    if (fadeIn > 0) opacity = min(opacity, at / fadeIn);
    if (fadeOut > 0) opacity = min(opacity, left / fadeOut);
    return opacity.clamp(0.0, 1.0);
  }

  /// Enlargement at [local].
  double zoomAt(Duration local) {
    if (zoom == ZoomMode.none) return 1;
    final total = max(1, length.inMicroseconds);
    final p = (local.inMicroseconds / total).clamp(0.0, 1.0);
    final eased = p * p * (3 - 2 * p);
    final extra = zoomAmount - 1;
    return switch (zoom) {
      ZoomMode.zoomIn => 1 + extra * eased,
      ZoomMode.zoomOut => zoomAmount - extra * eased,
      // A quick hit that settles like a spring.
      ZoomMode.punch =>
        1 +
            extra *
                exp(-5 * local.inMicroseconds / 1e6) *
                cos(9 * local.inMicroseconds / 1e6).abs(),
      ZoomMode.none => 1,
    };
  }

  Clip copyWith({
    int? id,
    Duration? trimStart,
    Duration? trimEnd,
    double? speed,
    ZoomMode? zoom,
    double? zoomAmount,
    double? fadeIn,
    double? fadeOut,
    double? volume,
    bool? muted,
    FitMode? fit,
  }) => Clip(
    id: id ?? this.id,
    path: path,
    name: name,
    isImage: isImage,
    width: width,
    height: height,
    sourceDuration: sourceDuration,
    hasAudio: hasAudio,
    trimStart: trimStart ?? this.trimStart,
    trimEnd: trimEnd ?? this.trimEnd,
    speed: speed ?? this.speed,
    zoom: zoom ?? this.zoom,
    zoomAmount: zoomAmount ?? this.zoomAmount,
    fadeIn: fadeIn ?? this.fadeIn,
    fadeOut: fadeOut ?? this.fadeOut,
    volume: volume ?? this.volume,
    muted: muted ?? this.muted,
    fit: fit ?? this.fit,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'path': path,
    'name': name,
    'isImage': isImage,
    'width': width,
    'height': height,
    'sourceDuration': sourceDuration.inMicroseconds,
    'hasAudio': hasAudio,
    'trimStart': trimStart.inMicroseconds,
    'trimEnd': trimEnd.inMicroseconds,
    'speed': speed,
    'zoom': zoom.name,
    'zoomAmount': zoomAmount,
    'fadeIn': fadeIn,
    'fadeOut': fadeOut,
    'volume': volume,
    'muted': muted,
    'fit': fit.name,
  };

  factory Clip.fromJson(Map<String, dynamic> j) => Clip(
    id: j['id'] as int,
    path: j['path'] as String,
    name: j['name'] as String,
    isImage: j['isImage'] as bool,
    width: j['width'] as int,
    height: j['height'] as int,
    sourceDuration: _micros(j['sourceDuration']),
    hasAudio: j['hasAudio'] as bool,
    trimStart: _micros(j['trimStart']),
    trimEnd: _micros(j['trimEnd']),
    speed: _number(j['speed']),
    zoom: ZoomMode.values.byName(j['zoom'] as String),
    zoomAmount: _number(j['zoomAmount']),
    fadeIn: _number(j['fadeIn']),
    fadeOut: _number(j['fadeOut']),
    volume: _number(j['volume']),
    muted: j['muted'] as bool,
    fit: FitMode.values.byName(j['fit'] as String),
  );
}

class Music {
  const Music({
    required this.path,
    required this.name,
    required this.sourceDuration,
    required this.trimStart,
    required this.trimEnd,
    this.at = Duration.zero,
    this.volume = 0.8,
    this.muted = false,
    this.fadeOut = 1,
    this.speed = 1,
  });

  final String path;
  final String name;
  final Duration sourceDuration;
  final Duration trimStart;
  final Duration trimEnd;

  /// Where on the timeline it begins.
  final Duration at;
  final double volume;
  final bool muted;

  /// Seconds.
  final double fadeOut;

  /// Set when the sound was split off a slowed or sped-up clip.
  final double speed;

  /// Time it takes on the timeline.
  Duration get length => (trimEnd - trimStart) * (1 / speed);

  Music copyWith({
    Duration? trimStart,
    Duration? trimEnd,
    Duration? at,
    double? volume,
    bool? muted,
    double? fadeOut,
  }) => Music(
    path: path,
    name: name,
    sourceDuration: sourceDuration,
    trimStart: trimStart ?? this.trimStart,
    trimEnd: trimEnd ?? this.trimEnd,
    at: at ?? this.at,
    volume: volume ?? this.volume,
    muted: muted ?? this.muted,
    fadeOut: fadeOut ?? this.fadeOut,
    speed: speed,
  );

  Map<String, dynamic> toJson() => {
    'path': path,
    'name': name,
    'sourceDuration': sourceDuration.inMicroseconds,
    'trimStart': trimStart.inMicroseconds,
    'trimEnd': trimEnd.inMicroseconds,
    'at': at.inMicroseconds,
    'volume': volume,
    'muted': muted,
    'fadeOut': fadeOut,
    'speed': speed,
  };

  factory Music.fromJson(Map<String, dynamic> j) => Music(
    path: j['path'] as String,
    name: j['name'] as String,
    sourceDuration: _micros(j['sourceDuration']),
    trimStart: _micros(j['trimStart']),
    trimEnd: _micros(j['trimEnd']),
    at: _micros(j['at']),
    volume: _number(j['volume']),
    muted: j['muted'] as bool,
    fadeOut: _number(j['fadeOut']),
    speed: j['speed'] == null ? 1 : _number(j['speed']),
  );
}

/// Something drawn over the picture for a stretch of time.
sealed class Layer {
  const Layer({
    required this.id,
    required this.at,
    required this.length,
    required this.x,
    required this.y,
    required this.size,
    required this.colour,
  });

  final int id;
  final Duration at;
  final Duration length;

  /// Centre, as a fraction of the frame.
  final double x;
  final double y;

  /// Height as a fraction of the frame's height.
  final double size;

  /// ARGB.
  final int colour;

  Duration get end => at + length;

  bool isShownAt(Duration time) => time >= at && time < end;

  String get title;

  Layer change({
    int? id,
    Duration? at,
    Duration? length,
    double? x,
    double? y,
    double? size,
    int? colour,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'at': at.inMicroseconds,
    'length': length.inMicroseconds,
    'x': x,
    'y': y,
    'size': size,
    'colour': colour,
  };

  static Layer fromJson(Map<String, dynamic> j) => switch (j['type']) {
    'text' => TextLayer.fromJson(j),
    'media' => MediaLayer.fromJson(j),
    _ => AddonLayer.fromJson(j),
  };
}

/// An add-on the person uploaded: a short video or GIF. It is painted into the
/// picture before the style, so it takes on the style too.
class MediaLayer extends Layer {
  const MediaLayer({
    required super.id,
    required this.file,
    required this.name,
    required this.sourceWidth,
    required this.sourceHeight,
    required this.mediaLength,
    required super.at,
    required super.length,
    this.blend = AddonBlend.normal,
    super.x = 0.5,
    super.y = 0.5,
    super.size = 0.4,
    super.colour = 0xFFFFFFFF,
  });

  /// The copy kept in the add-on library.
  final String file;
  final String name;
  final int sourceWidth;
  final int sourceHeight;

  /// One run of the clip; it repeats if the layer lasts longer.
  final Duration mediaLength;
  final AddonBlend blend;

  @override
  String get title => name;

  @override
  MediaLayer change({
    int? id,
    Duration? at,
    Duration? length,
    double? x,
    double? y,
    double? size,
    int? colour,
    AddonBlend? blend,
  }) => MediaLayer(
    id: id ?? this.id,
    file: file,
    name: name,
    sourceWidth: sourceWidth,
    sourceHeight: sourceHeight,
    mediaLength: mediaLength,
    blend: blend ?? this.blend,
    at: at ?? this.at,
    length: length ?? this.length,
    x: x ?? this.x,
    y: y ?? this.y,
    size: size ?? this.size,
    colour: colour ?? this.colour,
  );

  @override
  Map<String, dynamic> toJson() => {
    ...super.toJson(),
    'type': 'media',
    'file': file,
    'name': name,
    'sourceWidth': sourceWidth,
    'sourceHeight': sourceHeight,
    'mediaLength': mediaLength.inMicroseconds,
    'blend': blend.name,
  };

  factory MediaLayer.fromJson(Map<String, dynamic> j) => MediaLayer(
    id: j['id'] as int,
    file: j['file'] as String,
    name: j['name'] as String,
    sourceWidth: j['sourceWidth'] as int,
    sourceHeight: j['sourceHeight'] as int,
    mediaLength: _micros(j['mediaLength']),
    blend: AddonBlend.values.byName(j['blend'] as String),
    at: _micros(j['at']),
    length: _micros(j['length']),
    x: _number(j['x']),
    y: _number(j['y']),
    size: _number(j['size']),
    colour: j['colour'] as int,
  );
}

class AddonLayer extends Layer {
  const AddonLayer({
    required super.id,
    required this.kind,
    required super.at,
    required super.length,
    super.x = 0.5,
    super.y = 0.5,
    super.size = 0.3,
    super.colour = 0xFFFFFFFF,
  });

  final AddonKind kind;

  @override
  String get title => kind.label;

  @override
  AddonLayer change({
    int? id,
    Duration? at,
    Duration? length,
    double? x,
    double? y,
    double? size,
    int? colour,
  }) => AddonLayer(
    id: id ?? this.id,
    kind: kind,
    at: at ?? this.at,
    length: length ?? this.length,
    x: x ?? this.x,
    y: y ?? this.y,
    size: size ?? this.size,
    colour: colour ?? this.colour,
  );

  @override
  Map<String, dynamic> toJson() => {
    ...super.toJson(),
    'type': 'addon',
    'kind': kind.name,
  };

  factory AddonLayer.fromJson(Map<String, dynamic> j) => AddonLayer(
    id: j['id'] as int,
    kind: AddonKind.values.byName(j['kind'] as String),
    at: _micros(j['at']),
    length: _micros(j['length']),
    x: _number(j['x']),
    y: _number(j['y']),
    size: _number(j['size']),
    colour: j['colour'] as int,
  );
}

class TextLayer extends Layer {
  const TextLayer({
    required super.id,
    required this.text,
    required super.at,
    required super.length,
    this.look = TextLook.plain,
    this.motion = TextMotion.fade,
    super.x = 0.5,
    super.y = 0.8,
    super.size = 0.1,
    super.colour = 0xFFFFFFFF,
  });

  final String text;
  final TextLook look;
  final TextMotion motion;

  @override
  String get title => text.split('\n').first;

  @override
  TextLayer change({
    int? id,
    Duration? at,
    Duration? length,
    double? x,
    double? y,
    double? size,
    int? colour,
    String? text,
    TextLook? look,
    TextMotion? motion,
  }) => TextLayer(
    id: id ?? this.id,
    text: text ?? this.text,
    look: look ?? this.look,
    motion: motion ?? this.motion,
    at: at ?? this.at,
    length: length ?? this.length,
    x: x ?? this.x,
    y: y ?? this.y,
    size: size ?? this.size,
    colour: colour ?? this.colour,
  );

  @override
  Map<String, dynamic> toJson() => {
    ...super.toJson(),
    'type': 'text',
    'text': text,
    'look': look.name,
    'motion': motion.name,
  };

  factory TextLayer.fromJson(Map<String, dynamic> j) => TextLayer(
    id: j['id'] as int,
    text: j['text'] as String,
    look: TextLook.values.byName(j['look'] as String),
    motion: TextMotion.values.byName(j['motion'] as String),
    at: _micros(j['at']),
    length: _micros(j['length']),
    x: _number(j['x']),
    y: _number(j['y']),
    size: _number(j['size']),
    colour: j['colour'] as int,
  );
}

/// A clip together with where it sits on the timeline.
typedef Placed = ({Clip clip, int index, Duration at});

class Project {
  const Project({
    this.clips = const [],
    this.music,
    this.layers = const [],
    this.settings = const AsciiSettings(),
    this.style = VideoStyle.ascii,
    this.comic = const ComicSettings(),
    this.retro = const RetroSettings(),
    this.cyber = const CyberSettings(),
    this.aspect = Aspect.auto,
    this.resolution = 1280,
    this.fps = 60,
    this.short = true,
  });

  final List<Clip> clips;
  final Music? music;
  final List<Layer> layers;
  /// Choices for the ASCII style.
  final AsciiSettings settings;
  final VideoStyle style;

  /// Choices for the comic style.
  final ComicSettings comic;

  /// Choices for the console style.
  final RetroSettings retro;

  /// Choices for the neon style.
  final CyberSettings cyber;

  /// What repaints the picture; null for ASCII, which types it out instead.
  LookSettings? get look => switch (style) {
    VideoStyle.comic => comic,
    VideoStyle.retro => retro,
    VideoStyle.cyberpunk => cyber,
    _ => null,
  };
  final Aspect aspect;

  /// Pictures are held for two frames, as the comic style can ask.
  bool get onTwos => style == VideoStyle.comic && comic.onTwos;

  /// Longest side of the output in pixels.
  final int resolution;
  final int fps;

  /// Stop the export at [shortLimit]. Turn off for a video of any length.
  final bool short;

  bool get isEmpty => clips.isEmpty;

  Duration get timelineLength =>
      clips.fold(Duration.zero, (total, c) => total + c.length);

  /// What will actually be exported.
  Duration get outputLength {
    final all = timelineLength;
    return short && all > shortLimit ? shortLimit : all;
  }

  int get frameCount =>
      (outputLength.inMicroseconds * fps / 1e6 + 1e-6).floor();

  /// Output size in pixels; both sides even, as encoders require.
  ({int width, int height}) get frameSize {
    var across = aspect.across.toDouble();
    var down = aspect.down.toDouble();
    if (aspect == Aspect.auto) {
      final first = clips.firstOrNull;
      across = first?.width.toDouble() ?? 16;
      down = first?.height.toDouble() ?? 9;
    }
    var scale = resolution / max(across, down);
    // Never enlarge the only footage there is.
    if (aspect == Aspect.auto && clips.isNotEmpty) scale = min(scale, 1);
    int even(double v) => max(2, (v / 2 + 1e-6).floor() * 2);
    return (width: even(across * scale), height: even(down * scale));
  }

  Iterable<Placed> get placed sync* {
    var at = Duration.zero;
    for (var i = 0; i < clips.length; i++) {
      yield (clip: clips[i], index: i, at: at);
      at += clips[i].length;
    }
  }

  /// The clip on screen at [time]; past the end, the last one.
  Placed? clipAt(Duration time) {
    Placed? last;
    for (final entry in placed) {
      if (time < entry.at + entry.clip.length) return entry;
      last = entry;
    }
    return last;
  }

  Clip? clip(int id) => clips.where((c) => c.id == id).firstOrNull;

  Layer? layer(int id) => layers.where((l) => l.id == id).firstOrNull;

  int get nextId {
    var highest = 0;
    for (final c in clips) {
      highest = max(highest, c.id);
    }
    for (final l in layers) {
      highest = max(highest, l.id);
    }
    return highest + 1;
  }

  Project replaceClip(Clip next) =>
      copyWith(clips: [for (final c in clips) c.id == next.id ? next : c]);

  Project replaceLayer(Layer next) =>
      copyWith(layers: [for (final l in layers) l.id == next.id ? next : l]);

  /// Cuts the clip under [time] in two. Returns this project unchanged when
  /// the cut would leave a sliver.
  Project splitAt(Duration time) {
    final entry = clipAt(time);
    if (entry == null) return this;
    final clip = entry.clip;
    final local = time - entry.at;
    const least = Duration(milliseconds: 100);
    if (local < least || clip.length - local < least) return this;
    final cut = clip.sourceAt(local);
    final first = clip.copyWith(trimEnd: cut, fadeOut: 0);
    final second = clip.copyWith(id: nextId, trimStart: cut, fadeIn: 0);
    return copyWith(
      clips: [
        ...clips.take(entry.index),
        first,
        second,
        ...clips.skip(entry.index + 1),
      ],
    );
  }

  Project moveClip(int id, int to) {
    final from = clips.indexWhere((c) => c.id == id);
    if (from < 0) return this;
    final next = [...clips];
    final moved = next.removeAt(from);
    next.insert(to.clamp(0, next.length), moved);
    return copyWith(clips: next);
  }

  Project copyWith({
    List<Clip>? clips,
    Music? music,
    bool removeMusic = false,
    List<Layer>? layers,
    AsciiSettings? settings,
    VideoStyle? style,
    ComicSettings? comic,
    RetroSettings? retro,
    CyberSettings? cyber,
    Aspect? aspect,
    int? resolution,
    int? fps,
    bool? short,
  }) => Project(
    clips: clips ?? this.clips,
    music: removeMusic ? null : music ?? this.music,
    layers: layers ?? this.layers,
    settings: settings ?? this.settings,
    style: style ?? this.style,
    comic: comic ?? this.comic,
    retro: retro ?? this.retro,
    cyber: cyber ?? this.cyber,
    aspect: aspect ?? this.aspect,
    resolution: resolution ?? this.resolution,
    fps: fps ?? this.fps,
    short: short ?? this.short,
  );

  Map<String, dynamic> toJson() => {
    'version': 1,
    'clips': [for (final c in clips) c.toJson()],
    'music': music?.toJson(),
    'layers': [for (final l in layers) l.toJson()],
    'settings': settingsToJson(settings),
    'style': style.name,
    'comic': comic.toJson(),
    'retro': retro.toJson(),
    'cyber': cyber.toJson(),
    'aspect': aspect.name,
    'resolution': resolution,
    'fps': fps,
    'short': short,
  };

  factory Project.fromJson(Map<String, dynamic> j) => Project(
    clips: [
      for (final c in j['clips'] as List)
        Clip.fromJson(c as Map<String, dynamic>),
    ],
    music: j['music'] == null
        ? null
        : Music.fromJson(j['music'] as Map<String, dynamic>),
    layers: [
      for (final l in j['layers'] as List)
        Layer.fromJson(l as Map<String, dynamic>),
    ],
    settings: settingsFromJson(j['settings'] as Map<String, dynamic>),
    // Projects saved before there were styles are ASCII ones.
    // Projects saved by 1.0.0 call the retro style 'ps2'.
    style: VideoStyle.values.byName(switch (j['style'] as String?) {
      'ps2' => 'retro',
      final name => name ?? 'ascii',
    }),
    comic: j['comic'] == null
        ? const ComicSettings()
        : ComicSettings.fromJson(j['comic'] as Map<String, dynamic>),
    retro: (j['retro'] ?? j['ps2']) == null
        ? const RetroSettings()
        : RetroSettings.fromJson(
            (j['retro'] ?? j['ps2']) as Map<String, dynamic>,
          ),
    cyber: j['cyber'] == null
        ? const CyberSettings()
        : CyberSettings.fromJson(j['cyber'] as Map<String, dynamic>),
    aspect: Aspect.values.byName(j['aspect'] as String),
    resolution: j['resolution'] as int,
    fps: j['fps'] as int,
    short: j['short'] as bool,
  );
}

Map<String, dynamic> settingsToJson(AsciiSettings s) => {
  'columns': s.columns,
  'characters': s.characters,
  'textMode': s.textMode.name,
  'colorMode': s.colorMode.name,
  'tint': s.tint,
  'background': s.background,
  'contrast': s.contrast,
  'invert': s.invert,
};

AsciiSettings settingsFromJson(Map<String, dynamic> j) => AsciiSettings(
  columns: j['columns'] as int,
  characters: j['characters'] as String,
  textMode: TextMode.values.byName(j['textMode'] as String),
  colorMode: ColorMode.values.byName(j['colorMode'] as String),
  tint: j['tint'] as int,
  background: j['background'] as int,
  contrast: _number(j['contrast']),
  invert: j['invert'] as bool,
);

Duration _micros(Object? value) => Duration(microseconds: value as int);

double _number(Object? value) => (value as num).toDouble();

/// The clock the styles animate to, in 24ths of a second, so that what they
/// draw keeps its pace whatever the frame rate of the video.
double beatAt(Duration time) => time.inMicroseconds * 24 / 1e6;

/// Which of the twelve pictures a second [time] is in, for movement on twos.
int twosAt(Duration time) => (time.inMicroseconds * 12 / 1e6 + 1e-3).floor();
