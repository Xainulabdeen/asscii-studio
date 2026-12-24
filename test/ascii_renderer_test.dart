import 'dart:typed_data';

import 'package:ascii_studio/engine/ascii_renderer.dart';
import 'package:ascii_studio/engine/ascii_settings.dart';
import 'package:ascii_studio/engine/image_codec.dart';
import 'package:flutter_test/flutter_test.dart';

/// Two 4x4 characters: blank and completely filled, listed heaviest first.
final atlas = GlyphAtlas(4, 4, [
  Uint8List(16)..fillRange(0, 16, 255),
  Uint8List(16),
]);

RawFrame solid(int width, int height, int r, int g, int b) {
  final bytes = Uint8List(width * height * 4);
  for (var i = 0; i < bytes.length; i += 4) {
    bytes.setRange(i, i + 4, [r, g, b, 255]);
  }
  return RawFrame(bytes, width, height);
}

List<int> firstPixel(RawFrame frame) => frame.rgba.sublist(0, 4);

void main() {
  test('bright areas get the heavier character in the source colour', () {
    final out = renderAscii(solid(8, 8, 200, 250, 220), const AsciiSettings(), atlas);
    expect(firstPixel(out), [200, 250, 220, 255]);
  });

  test('dark areas stay as background', () {
    final out = renderAscii(solid(8, 8, 10, 10, 10), const AsciiSettings(), atlas);
    expect(firstPixel(out), [0, 0, 0, 255]);
  });

  test('invert swaps light and dark', () {
    final out = renderAscii(
      solid(8, 8, 10, 10, 10),
      const AsciiSettings(invert: true, colorMode: ColorMode.mono),
      atlas,
    );
    expect(firstPixel(out), [255, 255, 255, 255]);
  });

  test('on a white background dark areas are inked black', () {
    final out = renderAscii(
      solid(8, 8, 10, 10, 10),
      const AsciiSettings(background: 0xFFFFFFFF, colorMode: ColorMode.mono),
      atlas,
    );
    expect(firstPixel(out), [0, 0, 0, 255]);
  });

  test('tint replaces the source colour', () {
    final out = renderAscii(
      solid(8, 8, 255, 255, 255),
      const AsciiSettings(colorMode: ColorMode.tint, tint: 0xFF112233),
      atlas,
    );
    expect(firstPixel(out), [0x11, 0x22, 0x33, 255]);
  });

  test('frames that do not divide into whole cells keep their size', () {
    final out = renderAscii(solid(10, 6, 255, 255, 255), const AsciiSettings(), atlas);
    expect((out.width, out.height), (10, 6));
    expect(out.rgba.sublist(out.rgba.length - 4), [255, 255, 255, 255]);
  });

  test('NV12 output uses limited-range BT.709', () {
    final cells = averageCells(solid(8, 8, 255, 255, 255), 4, 4);
    final picture = composeAsciiNv12(
      cells,
      8,
      8,
      const AsciiSettings(colorMode: ColorMode.mono),
      atlas,
    );
    expect(picture.length, 8 * 8 * 3 ~/ 2);
    expect(picture.first, 235); // white
    expect(picture.sublist(64, 66), [128, 128]); // no colour
  });

  test('NV12 leaves the background where nothing is drawn', () {
    final picture = composeAsciiNv12(
      averageCells(solid(8, 8, 0, 0, 0), 4, 4),
      8,
      8,
      const AsciiSettings(),
      atlas,
    );
    expect(picture.first, 16); // black
  });

  test('the column count follows the chosen detail', () {
    expect(cellWidthFor(1280, 120), 11);
    expect(cellWidthFor(854, 240), 4);
    expect(gridFor(854, 480, 7, 12), (columns: 122, rows: 40));
  });

  test('NV12 colour is right where one sample straddles two odd cells', () {
    const solidAtlas3 = 3;
    final odd = GlyphAtlas(solidAtlas3, 3, [Uint8List(9)..fillRange(0, 9, 255)]);
    const red = AsciiSettings(colorMode: ColorMode.tint, tint: 0xFFFF0000);
    final picture = composeAsciiNv12(
      averageCells(solid(6, 6, 255, 255, 255), 3, 3),
      6,
      6,
      red,
      odd,
    );
    // Every pixel is inked red, so all nine colour samples must agree.
    final colour = picture.sublist(36);
    for (var i = 0; i < colour.length; i += 2) {
      expect(colour[i], closeTo(colour[0], 2));
      expect(colour[i + 1], closeTo(colour[1], 2));
    }
    expect(colour[1], greaterThan(230));
  });

  test('fitSize never upscales and always returns even sides', () {
    expect(fitSize(1921, 1081, 720), (width: 720, height: 404));
    expect(fitSize(301, 201, 720), (width: 300, height: 200));
  });
}
