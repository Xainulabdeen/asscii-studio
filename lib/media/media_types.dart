import 'dart:typed_data';

import '../engine/ascii_renderer.dart';
import '../engine/ascii_settings.dart';
import '../engine/depth.dart';
import '../engine/frame_composer.dart';
import '../engine/look.dart';
import '../engine/sticker.dart';
import '../project/project.dart';

typedef ProgressCallback = void Function(double fraction, String stage);

/// What an export did, and where the file went when the platform says.
typedef SavedFile = ({String message, String? path});

typedef VideoInfo = ({
  int width,
  int height,
  Duration duration,
  bool hasAudio,
});

/// One output frame's ingredients: a source picture, where it goes, and which
/// clip it came from.
typedef TimelineFrame = ({
  Duration time,
  RawFrame source,
  Placement at,
  int clip,
});

/// Draws frames for playback on other threads, several at a time.
abstract class LiveRenderer {
  /// How many frames it can usefully be working on.
  int get size;

  /// Draws what follows with these settings.
  void update({
    required AsciiSettings settings,
    required GlyphAtlas atlas,
    LookSettings? look,
  });

  /// The finished picture of one frame.
  Future<RawFrame> render(
    TimelineFrame frame,
    Int32List overlay, {
    List<Sticker> stickers,
    double beat,
    DepthMap? depth,
  });

  void close();
}

/// An uploaded add-on in the library.
class AddonAsset {
  const AddonAsset({
    required this.file,
    required this.name,
    required this.width,
    required this.height,
    required this.length,
    required this.blend,
  });

  final String file;
  final String name;
  final int width;
  final int height;
  final Duration length;

  /// The background removal suggested when it was uploaded.
  final AddonBlend blend;
}

class CancelToken {
  bool isCancelled = false;

  void throwIfCancelled() {
    if (isCancelled) throw const RenderCancelled();
  }
}

class RenderCancelled implements Exception {
  const RenderCancelled();
}

/// A message that is safe to show to the person using the app.
class MediaException implements Exception {
  const MediaException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// A finished video waiting in a temporary file to be exported.
class RenderedVideo {
  const RenderedVideo(this.path, {required this.frames});

  final String path;
  final int frames;
}

/// The sound of a stretch of the edit, ready to play alongside its frames.
abstract class Sound {
  /// Returns whether it began.
  bool start();

  void stop();
}
