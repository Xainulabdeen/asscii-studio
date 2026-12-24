import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import '../engine/ascii_renderer.dart';
import '../engine/ascii_settings.dart';
import '../engine/depth.dart';
import '../engine/frame_composer.dart';
import '../engine/look.dart';
import '../engine/sticker.dart';
import 'addon_library_native.dart';
import 'media_types.dart';

typedef _Job = ({
  int width,
  int height,
  AsciiSettings settings,
  GlyphAtlas atlas,
  List<Sprite> sprites,

  /// Set for the painted styles; null for ASCII.
  LookSettings? look,

  /// Give the picture as RGBA, to be shown, not as NV12, to be encoded.
  bool rgba,
});

typedef _Frame = ({
  TransferableTypedData source,
  int sourceWidth,
  int sourceHeight,
  Placement at,
  TransferableTypedData overlay,
  List<Sticker> stickers,
  double beat,
  ({TransferableTypedData near, int width, int height, bool still})? depth,

  /// New settings, sent to each thread once after they change.
  _Job? job,
});

/// Long-lived isolates that style frames side by side, one per spare CPU thread.
class RenderPool {
  RenderPool._(this._workers, this._job);

  final List<_Worker> _workers;
  var _next = 0;
  _Job _job;
  var _version = 0;

  /// Leaves two threads for FFmpeg and the interface.
  static int get defaultSize => (Platform.numberOfProcessors - 2).clamp(1, 12);

  static Future<RenderPool> start({
    required int width,
    required int height,
    required AsciiSettings settings,
    required GlyphAtlas atlas,
    List<Sprite> sprites = const [],
    LookSettings? look,
    int? size,
    bool rgba = false,
  }) async {
    final job = (
      width: width,
      height: height,
      settings: settings,
      atlas: atlas,
      sprites: sprites,
      look: look,
      rgba: rgba,
    );
    return RenderPool._(
      await Future.wait([
        for (var i = 0; i < (size ?? defaultSize); i++) _Worker.spawn(job),
      ]),
      job,
    );
  }

  int get size => _workers.length;

  /// Uses these settings for the frames asked for from now on.
  void update({
    required AsciiSettings settings,
    required GlyphAtlas atlas,
    LookSettings? look,
  }) {
    if (identical(settings, _job.settings) &&
        identical(atlas, _job.atlas) &&
        identical(look, _job.look)) {
      return;
    }
    _job = (
      width: _job.width,
      height: _job.height,
      settings: settings,
      atlas: atlas,
      sprites: _job.sprites,
      look: look,
      rgba: _job.rgba,
    );
    _version++;
  }

  /// Turns one frame into an NV12 picture, or RGBA. Calls may overlap.
  Future<Uint8List> render(
    TimelineFrame frame,
    Int32List overlay, {
    List<Sticker> stickers = const [],
    double beat = 0,
    DepthMap? depth,
  }) {
    final worker = _workers[_next++ % _workers.length];
    final changed = worker.version != _version;
    worker.version = _version;
    return worker.render((
        source: TransferableTypedData.fromList([frame.source.rgba]),
        sourceWidth: frame.source.width,
        sourceHeight: frame.source.height,
        at: frame.at,
        overlay: TransferableTypedData.fromList([overlay]),
        stickers: stickers,
        beat: beat,
        depth: depth == null
            ? null
            : (
                near: TransferableTypedData.fromList([depth.near]),
                width: depth.width,
                height: depth.height,
                still: depth.still,
              ),
        job: changed ? _job : null,
      ));
  }

  void close() {
    for (final worker in _workers) {
      worker.close();
    }
  }
}

class _Worker {
  _Worker._(this._port);

  final ReceivePort _port;
  final _ready = Completer<SendPort>();

  /// Which change of settings it has been told of.
  var version = 0;

  /// A worker answers in the order it was asked.
  final _waiting = Queue<Completer<Uint8List>>();
  late final Isolate _isolate;
  late final SendPort _send;

  static Future<_Worker> spawn(_Job job) async {
    final port = ReceivePort();
    final worker = _Worker._(port);
    port.listen(worker._receive);
    worker._isolate = await Isolate.spawn(
      _work,
      (job, port.sendPort),
      onError: port.sendPort,
      onExit: port.sendPort,
    );
    worker._send = await worker._ready.future;
    return worker;
  }

  var _dead = false;

  static const _stopped = MediaException(
    'A render thread stopped unexpectedly.',
  );

  Future<Uint8List> render(_Frame frame) {
    // Nothing would ever answer, so the export would hang.
    if (_dead) return Future.error(_stopped);
    final done = Completer<Uint8List>();
    _waiting.add(done);
    _send.send(frame);
    return done.future;
  }

  void _receive(Object? message) {
    switch (message) {
      case SendPort port:
        _ready.complete(port);
      case TransferableTypedData data:
        _waiting.removeFirst().complete(data.materialize().asUint8List());
      default: // An uncaught error or the isolate exiting.
        _fail();
    }
  }

  void _fail() {
    _dead = true;
    if (!_ready.isCompleted) _ready.completeError(_stopped);
    while (_waiting.isNotEmpty) {
      _waiting.removeFirst().completeError(_stopped);
    }
  }

  void close() {
    _port.close();
    _isolate.kill(priority: Isolate.immediate);
    _fail();
  }
}

void _work((_Job, SendPort) start) {
  var (job, reply) = start;
  final inbox = ReceivePort();
  // Kept between frames: it holds its tables.
  var painter = job.look?.painter(job.width, job.height);
  reply.send(inbox.sendPort);
  inbox.listen((message) {
    final frame = message as _Frame;
    if (frame.job case final next?) {
      job = next;
      painter = next.look?.painter(next.width, next.height);
    }
    final source = RawFrame(
      frame.source.materialize().asUint8List(),
      frame.sourceWidth,
      frame.sourceHeight,
    );
    final overlay = frame.overlay.materialize().asInt32List();
    final Uint8List picture;
    final depth = frame.depth;
    final paint = painter;
    if (paint == null && job.rgba) {
      picture = composeFrame(
        source,
        frame.at,
        job.width,
        job.height,
        job.settings,
        job.atlas,
        job.sprites,
        overlay,
        stickers: frame.stickers,
        read: stickerPixels,
      ).rgba;
    } else if (paint == null) {
      picture = composeAsciiNv12(
        asciiCells(
          source,
          frame.at,
          job.width,
          job.height,
          job.atlas,
          frame.stickers,
          stickerPixels,
        ),
        job.width,
        job.height,
        job.settings,
        job.atlas,
      );
      drawOverlayNv12(picture, job.width, job.height, job.sprites, overlay);
    } else {
      final painted = paintedFrame(
        source,
        frame.at,
        paint,
        frame.stickers,
        stickerPixels,
        frame.beat,
        job.sprites,
        overlay,
        depth: depth == null
            ? null
            : DepthMap(
                depth.near.materialize().asUint8List(),
                depth.width,
                depth.height,
                still: depth.still,
              ),
      );
      picture = job.rgba ? painted.rgba : rgbaToNv12(painted);
    }
    reply.send(TransferableTypedData.fromList([picture]));
  });
}
