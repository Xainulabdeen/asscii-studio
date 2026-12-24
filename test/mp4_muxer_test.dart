import 'dart:convert';
import 'dart:typed_data';

import 'package:ascii_studio/media/mp4_muxer.dart';
import 'package:flutter_test/flutter_test.dart';

int u32(Uint8List b, int at) => ByteData.sublistView(b).getUint32(at);

/// Where the box named [type] starts.
int find(Uint8List b, String type) {
  final name = ascii.encode(type);
  for (var i = 4; i + 4 <= b.length; i++) {
    if ([for (var j = 0; j < 4; j++) b[i + j] == name[j]].every((x) => x)) {
      return i - 4;
    }
  }
  return -1;
}

void main() {
  final video = Mp4VideoTrack(
    width: 640,
    height: 360,
    fps: 24,
    avcConfig: Uint8List.fromList([1, 100, 0, 40]),
    samples: [
      Mp4Sample(Uint8List.fromList([9, 9, 9])),
      Mp4Sample(Uint8List.fromList([7, 7]), isKey: false),
    ],
  );

  test('top-level boxes cover the file exactly, in order', () {
    final file = muxMp4(video);
    final types = <String>[];
    var at = 0;
    while (at < file.length) {
      types.add(ascii.decode(file.sublist(at + 4, at + 8)));
      at += u32(file, at);
    }
    expect(at, file.length);
    expect(types, ['ftyp', 'mdat', 'moov']);
  });

  test('sample sizes and offset point at the encoded data', () {
    final file = muxMp4(video);
    final stsz = find(file, 'stsz');
    expect([u32(file, stsz + 16), u32(file, stsz + 20), u32(file, stsz + 24)], [2, 3, 2]);
    final offset = u32(file, find(file, 'stco') + 16);
    expect(file.sublist(offset, offset + 5), [9, 9, 9, 7, 7]);
  });

  test('audio gets its own track, placed after the video data', () {
    final file = muxMp4(
      video,
      Mp4AudioTrack(
        sampleRate: 48000,
        channels: 2,
        config: Uint8List.fromList([0x11, 0x90]),
        samples: [Mp4Sample(Uint8List.fromList([5, 6]))],
      ),
    );
    expect(find(file, 'mp4a'), greaterThan(0));
    final second = file.sublist(find(file, 'mp4a') - 200);
    final offset = u32(second, find(second, 'stco') + 16);
    expect(file.sublist(offset, offset + 2), [5, 6]);
  });
}
