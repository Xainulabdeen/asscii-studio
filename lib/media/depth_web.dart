import '../engine/ascii_renderer.dart';
import '../engine/depth.dart';
import 'media_types.dart';

const _missing = MediaException('Reading depth needs the Windows app.');

/// Depth is read on the desktop only.
class DepthReader {
  static bool get available => false;

  static Future<DepthReader> shared() => Future.error(_missing);

  Future<DepthMap> read(RawFrame picture) => Future.error(_missing);
}
