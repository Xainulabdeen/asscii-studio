import '../engine/ascii_renderer.dart';
import '../engine/depth.dart';
import 'depth_native.dart' if (dart.library.js_interop) 'depth_web.dart';
import 'media_types.dart';

/// Depth for one run of frames: read once for each picture, and steadied from
/// frame to frame of a video.
class DepthFeed {
  DepthFeed([this._readers = const []]);

  /// Readers that take turns; none means the app's one shared reader.
  final List<DepthReader> _readers;
  var _turn = 0;

  final _smoother = DepthSmoother();
  RawFrame? _picture;
  Future<DepthMap>? _latest;
  int? _clip;

  /// The newest depth that is ready, and the clip it belongs to.
  DepthMap? _ready;
  int? _readyClip;
  var _busy = false;

  /// The depth of [frame]. [still] says it comes from a photo. [steady] blends
  /// it with the frame before, for frames taken in order; a frame looked at on
  /// its own is read as it is. Frames may be asked for before earlier ones are
  /// answered: they are steadied in the order asked.
  Future<DepthMap> of(
    TimelineFrame frame, {
    required bool still,
    bool steady = true,
  }) {
    final picture = frame.source.basis;
    if (identical(picture, _picture)) return _latest!;
    final fresh = still || !steady || frame.clip != _clip;
    final before = _latest;
    _picture = picture;
    _clip = frame.clip;
    final reading = _read(picture)..ignore();
    return _latest = () async {
      // A frame that failed has told its own caller.
      await before?.then<void>((_) {}, onError: (_) {});
      DepthMap map;
      try {
        map = await reading;
      } catch (_) {
        // Tried again the next time it is asked for.
        if (identical(_picture, picture)) {
          _picture = null;
          _clip = null;
        }
        rethrow;
      }
      if (fresh) _smoother.reset();
      map = still ? map.asStill() : _smoother.add(map);
      _readyClip = frame.clip;
      return _ready = map;
    }();
  }

  Future<DepthMap> _read(RawFrame picture) async {
    final reader = _readers.isEmpty
        ? await DepthReader.shared()
        : _readers[_turn++ % _readers.length];
    return reader.read(picture);
  }

  /// For playback, which cannot wait: the newest depth of this clip, while
  /// [frame] is read for the frames that follow.
  Future<DepthMap> latest(TimelineFrame frame, {required bool still}) async {
    final map = _ready;
    if (map == null || frame.clip != _readyClip) {
      // One reading of a clip is enough to wait for.
      if (frame.clip == _clip && _latest != null) return _latest!;
      return of(frame, still: still);
    }
    if (!identical(frame.source.basis, _picture) && !_busy) {
      _busy = true;
      of(frame, still: still).whenComplete(() => _busy = false).ignore();
    }
    return map;
  }
}
