import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'ascii_renderer.dart';

/// Decodes a PNG/JPEG/WebP, shrinking it so its longer side is at most [maxSide].
/// Output dimensions are even, as video encoders require.
Future<RawFrame> decodeImage(Uint8List bytes, {int? maxSide}) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  // Takes ownership of the buffer. Reading sizes from an ImageDescriptor
  // is not supported on the web, so the size is chosen in this callback.
  final codec = await ui.instantiateImageCodecWithSize(
    buffer,
    getTargetSize: (width, height) {
      final size = fitSize(width, height, maxSide);
      return ui.TargetImageSize(width: size.width, height: size.height);
    },
  );
  final image = (await codec.getNextFrame()).image;
  final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  final frame = RawFrame(
    Uint8List.fromList(
      data!.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
    ),
    image.width,
    image.height,
  );
  image.dispose();
  codec.dispose();
  return frame;
}

/// Scales [width]x[height] to fit [maxSide] without upscaling, rounded to even.
({int width, int height}) fitSize(int width, int height, int? maxSide) {
  final longer = width > height ? width : height;
  final scale = maxSide == null || longer <= maxSide ? 1.0 : maxSide / longer;
  int even(double v) => v < 2 ? 2 : (v / 2 + 1e-6).floor() * 2;
  return (width: even(width * scale), height: even(height * scale));
}

Future<ui.Image> toUiImage(RawFrame frame) {
  final completer = Completer<ui.Image>();
  ui.decodeImageFromPixels(
    frame.rgba,
    frame.width,
    frame.height,
    ui.PixelFormat.rgba8888,
    completer.complete,
  );
  return completer.future;
}

Future<Uint8List> encodePng(RawFrame frame) async {
  final image = await toUiImage(frame);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
}
