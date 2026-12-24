import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'media_types.dart';

/// Saves through the browser's "Save as" dialog where there is one, otherwise
/// as a download. Returns null if cancelled.
Future<SavedFile?> saveExport(Uint8List bytes, String name, String mimeType) async {
  final blob = web.Blob(
    [bytes.toJS].toJS,
    web.BlobPropertyBag(type: mimeType),
  );

  if (globalContext.has('showSaveFilePicker')) {
    web.FileSystemFileHandle? handle;
    try {
      handle = await globalContext
          .callMethod<JSPromise<web.FileSystemFileHandle>>(
            'showSaveFilePicker'.toJS,
            {'suggestedName': name}.jsify(),
          )
          .toDart;
    } catch (error) {
      if (error.toString().contains('AbortError')) return null;
      // The dialog was refused (it needs a recent click): download instead.
    }
    if (handle != null) {
      final writable = await handle.createWritable().toDart;
      await writable.write(blob).toDart;
      await writable.close().toDart;
      return (message: 'Saved ${handle.name}', path: null);
    }
  }

  final url = web.URL.createObjectURL(blob);
  web.HTMLAnchorElement()
    ..href = url
    ..download = name
    ..click();
  // Releasing the address at once can leave the download empty.
  Timer(const Duration(minutes: 1), () => web.URL.revokeObjectURL(url));
  return (message: 'Download started: $name', path: null);
}
