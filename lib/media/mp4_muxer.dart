import 'dart:convert';
import 'dart:typed_data';

/// One encoded video or audio packet, listed in the order it is decoded.
class Mp4Sample {
  const Mp4Sample(this.data, {this.isKey = true, this.compositionOffset = 0});

  final Uint8List data;
  final bool isKey;

  /// Presentation time minus decode time, in the track's timescale.
  final int compositionOffset;
}

class Mp4VideoTrack {
  const Mp4VideoTrack({
    required this.width,
    required this.height,
    required this.fps,
    required this.avcConfig,
    required this.samples,
  });

  final int width;
  final int height;
  final int fps;

  /// The AVCDecoderConfigurationRecord reported by the H.264 encoder.
  final Uint8List avcConfig;
  final List<Mp4Sample> samples;
}

class Mp4AudioTrack {
  const Mp4AudioTrack({
    required this.sampleRate,
    required this.channels,
    required this.config,
    required this.samples,
  });

  final int sampleRate;
  final int channels;

  /// The AAC AudioSpecificConfig reported by the encoder.
  final Uint8List config;
  final List<Mp4Sample> samples;
}

const _movieTimescale = 1000;
const _videoTicksPerFrame = 1000;
const _aacFrameSize = 1024;

/// Writes a plain (not fragmented) MP4, the kind every player and editor opens.
Uint8List muxMp4(Mp4VideoTrack video, [Mp4AudioTrack? audio]) {
  final fileType = _box('ftyp', [
    ascii.encode('isom'),
    _u32(0x200),
    ascii.encode('isomiso2avc1mp41'),
  ]);
  final media = [
    for (final sample in video.samples) sample.data,
    for (final sample in audio?.samples ?? const <Mp4Sample>[]) sample.data,
  ];
  final mediaData = _box('mdat', media);

  final videoOffset = fileType.length + 8;
  final audioOffset =
      videoOffset + video.samples.fold<int>(0, (sum, s) => sum + s.data.length);

  final videoSeconds = video.samples.length / video.fps;
  final audioSeconds = audio == null
      ? 0.0
      : audio.samples.length * _aacFrameSize / audio.sampleRate;
  final movieDuration =
      ((videoSeconds > audioSeconds ? videoSeconds : audioSeconds) *
              _movieTimescale)
          .round();

  final movie = _box('moov', [
    _fullBox('mvhd', 0, 0, [
      _u32(0), _u32(0), // created, modified
      _u32(_movieTimescale),
      _u32(movieDuration),
      _u32(0x00010000), _u16(0x0100), // rate, volume
      Uint8List(10),
      _matrix(),
      Uint8List(24),
      _u32(audio == null ? 2 : 3), // next track id
    ]),
    _track(
      id: 1,
      duration: (videoSeconds * _movieTimescale).round(),
      timescale: video.fps * _videoTicksPerFrame,
      mediaDuration: video.samples.length * _videoTicksPerFrame,
      sampleTicks: _videoTicksPerFrame,
      handler: 'vide',
      header: _fullBox('vmhd', 0, 1, [Uint8List(8)]),
      entry: _avcEntry(video),
      samples: video.samples,
      chunkOffset: videoOffset,
      width: video.width,
      height: video.height,
    ),
    if (audio != null)
      _track(
        id: 2,
        duration: (audioSeconds * _movieTimescale).round(),
        timescale: audio.sampleRate,
        mediaDuration: audio.samples.length * _aacFrameSize,
        sampleTicks: _aacFrameSize,
        handler: 'soun',
        header: _fullBox('smhd', 0, 0, [Uint8List(4)]),
        entry: _aacEntry(audio),
        samples: audio.samples,
        chunkOffset: audioOffset,
      ),
  ]);

  return _join([fileType, mediaData, movie]);
}

Uint8List _track({
  required int id,
  required int duration,
  required int timescale,
  required int mediaDuration,
  required int sampleTicks,
  required String handler,
  required Uint8List header,
  required Uint8List entry,
  required List<Mp4Sample> samples,
  required int chunkOffset,
  int width = 0,
  int height = 0,
}) {
  final keys = [
    for (var i = 0; i < samples.length; i++)
      if (samples[i].isKey) i + 1,
  ];
  final reordered = samples.any((s) => s.compositionOffset != 0);

  return _box('trak', [
    _fullBox('tkhd', 0, 3, [
      _u32(0), _u32(0), // created, modified
      _u32(id), _u32(0),
      _u32(duration),
      Uint8List(8),
      _u16(0), _u16(0), // layer, group
      _u16(width == 0 ? 0x0100 : 0), _u16(0), // volume
      _matrix(),
      _u32(width << 16), _u32(height << 16),
    ]),
    _box('mdia', [
      _fullBox('mdhd', 0, 0, [
        _u32(0), _u32(0),
        _u32(timescale),
        _u32(mediaDuration),
        _u16(0x55C4), _u16(0), // language: undetermined
      ]),
      _fullBox('hdlr', 0, 0, [
        _u32(0),
        ascii.encode(handler),
        Uint8List(12),
        Uint8List(1), // empty name
      ]),
      _box('minf', [
        header,
        _box('dinf', [
          _fullBox('dref', 0, 0, [_u32(1), _fullBox('url ', 0, 1, [])]),
        ]),
        _box('stbl', [
          _fullBox('stsd', 0, 0, [_u32(1), entry]),
          _fullBox('stts', 0, 0, [
            _u32(1),
            _u32(samples.length),
            _u32(sampleTicks),
          ]),
          if (reordered)
            _fullBox('ctts', 1, 0, [
              _u32(samples.length),
              for (final s in samples) ...[_u32(1), _u32(s.compositionOffset)],
            ]),
          if (keys.length != samples.length)
            _fullBox('stss', 0, 0, [
              _u32(keys.length),
              for (final key in keys) _u32(key),
            ]),
          _fullBox('stsc', 0, 0, [
            _u32(1),
            _u32(1), _u32(samples.length), _u32(1), // everything in one chunk
          ]),
          _fullBox('stsz', 0, 0, [
            _u32(0),
            _u32(samples.length),
            for (final s in samples) _u32(s.data.length),
          ]),
          _fullBox('stco', 0, 0, [_u32(1), _u32(chunkOffset)]),
        ]),
      ]),
    ]),
  ]);
}

Uint8List _avcEntry(Mp4VideoTrack video) => _box('avc1', [
  Uint8List(6),
  _u16(1), // data reference
  Uint8List(16),
  _u16(video.width),
  _u16(video.height),
  _u32(0x00480000), _u32(0x00480000), // 72 dpi
  _u32(0),
  _u16(1), // frames per sample
  Uint8List(32), // compressor name
  _u16(0x0018), _u16(0xFFFF), // depth
  _box('avcC', [video.avcConfig]),
]);

Uint8List _aacEntry(Mp4AudioTrack audio) {
  Uint8List descriptor(int tag, List<List<int>> parts) {
    final body = _join(parts);
    return _join([
      [tag, body.length],
      body,
    ]);
  }

  return _box('mp4a', [
    Uint8List(6),
    _u16(1), // data reference
    Uint8List(8),
    _u16(audio.channels),
    _u16(16), // bits per sample
    _u32(0),
    _u32(audio.sampleRate << 16),
    _fullBox('esds', 0, 0, [
      descriptor(0x03, [
        _u16(0),
        [0],
        descriptor(0x04, [
          [0x40, 0x15, 0, 0, 0], // AAC, audio stream, buffer size
          _u32(192000),
          _u32(192000),
          descriptor(0x05, [audio.config]),
        ]),
        descriptor(0x06, [
          [0x02],
        ]),
      ]),
    ]),
  ]);
}

Uint8List _box(String type, List<List<int>> parts) {
  final length = parts.fold(8, (sum, part) => sum + part.length);
  return _join([_u32(length), ascii.encode(type), ...parts]);
}

Uint8List _fullBox(String type, int version, int flags, List<List<int>> parts) =>
    _box(type, [_u32(version << 24 | flags), ...parts]);

Uint8List _join(List<List<int>> parts) {
  final out = Uint8List(parts.fold(0, (sum, part) => sum + part.length));
  var at = 0;
  for (final part in parts) {
    out.setAll(at, part);
    at += part.length;
  }
  return out;
}

Uint8List _u16(int value) =>
    Uint8List(2)..buffer.asByteData().setUint16(0, value & 0xFFFF);

Uint8List _u32(int value) =>
    Uint8List(4)..buffer.asByteData().setUint32(0, value & 0xFFFFFFFF);

Uint8List _matrix() => _join([
  for (final v in const [0x10000, 0, 0, 0, 0x10000, 0, 0, 0, 0x40000000])
    _u32(v),
]);
