import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'media_types.dart';
import 'mp4_muxer.dart';

// package:web has no audio codec types, and these shapes serve video as well.
extension type _Chunk._(JSObject _) implements JSObject {
  external String get type;
  external int get timestamp;
  external int get byteLength;
  external void copyTo(JSUint8Array destination);
}

extension type _Metadata._(JSObject _) implements JSObject {
  external _DecoderConfig? get decoderConfig;
}

extension type _DecoderConfig._(JSObject _) implements JSObject {
  external JSAny? get description;
}

/// Accepts either an ArrayBuffer or a typed array.
@JS('Uint8Array')
extension type _Bytes._(JSUint8Array _) implements JSUint8Array {
  external factory _Bytes(JSAny source);
}

@JS('AudioEncoder')
extension type _AudioEncoder._(JSObject _) implements JSObject {
  external factory _AudioEncoder(JSObject init);
  external static JSPromise<_Support> isConfigSupported(JSObject config);
  external void configure(JSObject config);
  external void encode(_AudioData data);
  external JSPromise<JSAny?> flush();
  external void close();
}

extension type _Support._(JSObject _) implements JSObject {
  external bool get supported;
}

@JS('AudioData')
extension type _AudioData._(JSObject _) implements JSObject {
  external factory _AudioData(JSObject init);
  external void close();
}

Uint8List _read(_Chunk chunk) {
  final target = Uint8List(chunk.byteLength).toJS;
  chunk.copyTo(target);
  return target.toDart;
}

Uint8List? _description(_Metadata? metadata) {
  final source = metadata?.decoderConfig?.description;
  return source == null ? null : Uint8List.fromList(_Bytes(source).toDart);
}

const _unsupported = MediaException(
  'This browser cannot create MP4 video. Use a recent Chrome or Edge.',
);

/// Turns canvases into H.264 packets.
class H264Encoder {
  H264Encoder._(this.width, this.height, this.fps);

  final int width;
  final int height;
  final int fps;

  late final web.VideoEncoder _encoder;
  final _chunks = <({Uint8List data, bool isKey, int timestamp})>[];
  Uint8List? _config;
  String? _error;

  static Future<H264Encoder> open(int width, int height, int fps) async {
    if (!globalContextHas('VideoEncoder')) throw _unsupported;
    // High, Main, then Baseline profile, all at level 4.0 (up to 1080p30).
    for (final codec in ['avc1.640028', 'avc1.4d0028', 'avc1.420028']) {
      final config = web.VideoEncoderConfig(
        codec: codec,
        width: width,
        height: height,
        framerate: fps,
        bitrate: 12000000,
        avc: web.AvcEncoderConfig(format: 'avc'),
      );
      final support = await web.VideoEncoder.isConfigSupported(config).toDart;
      if (!support.supported) continue;

      final result = H264Encoder._(width, height, fps);
      result._encoder = web.VideoEncoder(
        web.VideoEncoderInit(
          output: ((_Chunk chunk, _Metadata? metadata) {
            result._config ??= _description(metadata);
            result._chunks.add((
              data: _read(chunk),
              isKey: chunk.type == 'key',
              timestamp: chunk.timestamp,
            ));
          }).toJS,
          error: ((JSObject error) => result._error = '$error').toJS,
        ),
      )..configure(config);
      return result;
    }
    throw _unsupported;
  }

  Future<void> add(web.HTMLCanvasElement canvas, int index) async {
    _check();
    final frame = web.VideoFrame(
      canvas,
      web.VideoFrameInit(
        timestamp: (index * 1e6 / fps).round(),
        duration: (1e6 / fps).round(),
      ),
    );
    _encoder.encode(
      frame,
      web.VideoEncoderEncodeOptions(keyFrame: index % (fps * 2) == 0),
    );
    frame.close();
    while (_encoder.encodeQueueSize > 4 && _error == null) {
      await Future<void>.delayed(const Duration(milliseconds: 4));
    }
  }

  Future<Mp4VideoTrack> finish() async {
    await _encoder.flush().toDart;
    _check();
    final config = _config;
    if (config == null || _chunks.isEmpty) {
      throw const MediaException('The video encoder produced nothing.');
    }
    return Mp4VideoTrack(
      width: width,
      height: height,
      fps: fps,
      avcConfig: config,
      samples: [
        for (var i = 0; i < _chunks.length; i++)
          Mp4Sample(
            _chunks[i].data,
            isKey: _chunks[i].isKey,
            compositionOffset:
                ((_chunks[i].timestamp * fps / 1e6).round() - i) * 1000,
          ),
      ],
    );
  }

  void close() {
    if (_encoder.state != 'closed') _encoder.close();
  }

  void _check() {
    if (_error != null) {
      throw MediaException('The video encoder stopped: $_error');
    }
  }
}

bool globalContextHas(String name) => globalContext.has(name);

const _sampleRate = 48000;
const _wholeFileLimit = 300 * 1024 * 1024;

/// The clip's sound as AAC. A missing [track] is explained by [note].
Future<({Mp4AudioTrack? track, String? note})> encodeClipAudio(
  String url,
  Duration start,
  Duration length,
) async {
  const silent = 'Exported without sound: no sound track could be read.';
  web.AudioBuffer buffer;
  var from = start;
  try {
    final response = await web.window.fetch(url.toJS).toDart;
    var blob = await response.blob().toDart;
    if (blob.size > _wholeFileLimit) {
      // Too large to decode whole: record just the clip, in real time.
      blob = await _recordSound(url, start, length);
      from = Duration.zero;
    }
    final decoder = web.OfflineAudioContext(
      2.toJS,
      1,
      _sampleRate,
    );
    buffer = await decoder
        .decodeAudioData(await blob.arrayBuffer().toDart)
        .toDart;
  } catch (_) {
    return (track: null, note: silent);
  }

  final first = (from.inMicroseconds * _sampleRate / 1e6).round();
  final wanted = (length.inMicroseconds * _sampleRate / 1e6).round();
  final count = first + wanted > buffer.length ? buffer.length - first : wanted;
  if (count <= 0) return (track: null, note: silent);

  final channels = buffer.numberOfChannels > 1 ? 2 : 1;
  final config = {
    'codec': 'mp4a.40.2',
    'sampleRate': _sampleRate,
    'numberOfChannels': channels,
    'bitrate': 192000,
  }.jsify() as JSObject;
  const noAac = 'Exported without sound: this browser cannot encode AAC.';
  if (!globalContextHas('AudioEncoder') ||
      !(await _AudioEncoder.isConfigSupported(config).toDart).supported) {
    return (track: null, note: noAac);
  }

  final samples = <Mp4Sample>[];
  Uint8List? description;
  var failed = false;
  final encoder = _AudioEncoder(
    _object({
      'output': ((_Chunk chunk, _Metadata? metadata) {
        description ??= _description(metadata);
        samples.add(Mp4Sample(_read(chunk)));
      }).toJS,
      'error': ((JSObject _) => failed = true).toJS,
    }),
  )..configure(config);

  final sources = [
    for (var c = 0; c < channels; c++) buffer.getChannelData(c).toDart,
  ];
  const block = 4800;
  for (var at = 0; at < count; at += block) {
    final frames = at + block > count ? count - at : block;
    final planes = Float32List(frames * channels);
    for (var c = 0; c < channels; c++) {
      planes.setRange(c * frames, (c + 1) * frames, sources[c], first + at);
    }
    final data = _AudioData(
      _object({
        'format': 'f32-planar'.toJS,
        'sampleRate': _sampleRate.toJS,
        'numberOfFrames': frames.toJS,
        'numberOfChannels': channels.toJS,
        'timestamp': (at * 1e6 / _sampleRate).round().toJS,
        'data': planes.toJS,
      }),
    );
    encoder.encode(data);
    data.close();
  }
  await encoder.flush().toDart;
  encoder.close();

  final asc = description;
  if (failed || asc == null || samples.isEmpty) {
    return (track: null, note: noAac);
  }
  return (
    track: Mp4AudioTrack(
      sampleRate: _sampleRate,
      channels: channels,
      config: asc,
      samples: samples,
    ),
    note: null,
  );
}

JSObject _object(Map<String, JSAny> properties) {
  final object = JSObject();
  for (final entry in properties.entries) {
    object.setProperty(entry.key.toJS, entry.value);
  }
  return object;
}

Future<web.Blob> _recordSound(String url, Duration start, Duration length) async {
  final element = web.HTMLAudioElement()..src = url;
  final ready = element.onLoadedData.first;
  await ready;
  final seeked = element.onSeeked.first;
  element.currentTime = start.inMicroseconds / 1e6;
  await seeked;

  final context = web.AudioContext();
  try {
    await context.resume().toDart;
    final destination = context.createMediaStreamDestination();
    // Routed only into the recording, so nothing plays out loud.
    context.createMediaElementSource(element).connect(destination);
    final recorder = web.MediaRecorder(destination.stream);
    final chunks = <web.Blob>[];
    recorder.ondataavailable = (web.BlobEvent event) {
      chunks.add(event.data);
    }.toJS;
    final stopped = Completer<void>();
    recorder.onstop = ((web.Event _) => stopped.complete()).toJS;
    recorder.start();
    await element.play().toDart;
    await Future<void>.delayed(length);
    recorder.stop();
    await stopped.future;
    element.pause();
    return web.Blob(chunks.toJS);
  } finally {
    await context.close().toDart;
  }
}
