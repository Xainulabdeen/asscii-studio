import 'dart:typed_data';

import '../engine/sticker.dart';
import '../project/project.dart';
import '../project/stickers.dart';
import 'media_types.dart';

/// Uploaded add-ons are video files, so the browser build has none.
const _desktopOnly = MediaException('Your own add-ons need the desktop app.');

const addonLimit = Duration(seconds: 10);

class AddonLibrary {
  AddonLibrary({String? root});

  final items = <AddonAsset>[];

  bool get supported => false;

  Future<void> load() async {}

  Future<AddonAsset> add(String path, String name) async => throw _desktopOnly;

  Future<void> remove(AddonAsset asset) async {}

  Frames? ready(MediaLayer layer, int fps) => null;

  Future<Frames> frames(MediaLayer layer, int fps) async => throw _desktopOnly;

  void close() {}
}

Uint8List stickerPixels(Sticker s) => throw _desktopOnly;

void closeStickerFiles() {}
