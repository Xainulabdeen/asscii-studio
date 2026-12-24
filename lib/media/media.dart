// `openVideo(PlatformFile)` for whichever platform this build targets.
export 'media_native.dart' if (dart.library.js_interop) 'media_web.dart';
export 'addon_library_native.dart'
    if (dart.library.js_interop) 'addon_library_web.dart';
export 'depth_feed.dart';
export 'depth_native.dart' if (dart.library.js_interop) 'depth_web.dart';
export 'media_types.dart';
