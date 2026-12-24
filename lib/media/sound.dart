import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

import 'media_types.dart';

typedef _PlaySoundNative = Int32 Function(Pointer<Utf16>, IntPtr, Uint32);
typedef _PlaySound = int Function(Pointer<Utf16>, int, int);

/// The Windows call that plays a WAV file without any extra library.
final _PlaySound _playSound = DynamicLibrary.open(
  'winmm.dll',
).lookupFunction<_PlaySoundNative, _PlaySound>('PlaySoundW');

const _async = 0x0001, _noDefault = 0x0002, _fromFile = 0x00020000;

/// A temporary WAV file, played once and deleted when stopped.
class WavSound implements Sound {
  WavSound(this.file);

  /// Sits alone in its own temporary folder.
  final File file;

  static WavSound? _current;
  Pointer<Utf16>? _path;
  Process? _player;
  var _stopped = false;

  @override
  bool start() {
    if (_stopped) return false;
    _current?.stop();
    _current = this;
    if (Platform.isWindows) {
      final path = _path = file.path.toNativeUtf16();
      return _playSound(path, 0, _async | _noDefault | _fromFile) != 0;
    }
    Process.start(Platform.isMacOS ? 'afplay' : 'aplay', [file.path]).then<void>(
      (player) {
        _player = player;
        if (_stopped) player.kill();
      },
      onError: (_) {}, // Without a player the picture plays silently.
    );
    return true;
  }

  @override
  void stop() {
    if (_stopped) return;
    _stopped = true;
    // Only silence the speakers if it is this sound they are playing.
    if (_current == this) {
      _current = null;
      if (Platform.isWindows) _playSound(nullptr, 0, 0);
      _player?.kill();
    }
    if (_path case final path?) malloc.free(path);
    try {
      file.parent.deleteSync(recursive: true);
    } on FileSystemException {
      // Left for the system's temp cleanup.
    }
  }
}
