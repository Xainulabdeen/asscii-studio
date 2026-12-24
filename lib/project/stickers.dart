import 'dart:math';

import '../engine/sticker.dart';
import 'project.dart';

/// An uploaded add-on decoded to a file of raw frames, one after another.
typedef Frames = ({String file, int width, int height, int count});

/// The uploaded add-ons showing at [time], placed on a picture that is
/// [sx]×[sy] times the size of the [output] frame.
List<Sticker> stickersAt(
  List<Layer> layers,
  Duration time, {
  required ({int width, int height}) output,
  required double sx,
  required double sy,
  required int fps,
  required Frames? Function(MediaLayer layer) framesFor,
}) => [
  for (final layer in layers)
    if (layer is MediaLayer && layer.isShownAt(time))
      if (framesFor(layer) case final frames?)
        () {
          final tall = layer.size * output.height;
          final wide = tall * layer.sourceWidth / layer.sourceHeight;
          final since = (time - layer.at).inMicroseconds;
          final left = (layer.end - time).inMicroseconds / 3e5;
          return (
            file: frames.file,
            frame: (since * fps / 1e6 + 1e-6).floor() % frames.count,
            sourceWidth: frames.width,
            sourceHeight: frames.height,
            left: (layer.x * output.width - wide / 2) * sx,
            top: (layer.y * output.height - tall / 2) * sy,
            width: wide * sx,
            height: tall * sy,
            opacity: min(1.0, left),
            glow: layer.blend == AddonBlend.glow,
          );
        }(),
];
