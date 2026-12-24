import 'dart:async';
import 'dart:collection';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import '../engine/ascii_renderer.dart';
import '../engine/depth.dart';
import 'media_types.dart';

const _model = 'depth_anything_v2_small.onnx';
const _runtime = 'onnxruntime.dll';

/// The longer side of the picture the model looks at. Larger finds finer
/// shapes and takes longer.
const depthDetail = 364;

/// Reads how near everything in a picture is, with the Depth Anything V2 Small
/// model run on this computer by Microsoft's ONNX Runtime, on its own thread.
class DepthReader {
  DepthReader._(this._port);

  static String? _foundRuntime, _foundModel;

  /// Looks beside the app first, then in the project.
  static bool _locate() {
    if (_foundModel != null) return true;
    if (!Platform.isWindows) return false;
    final sep = Platform.pathSeparator;
    final beside =
        '${File(Platform.resolvedExecutable).parent.path}${sep}depth';
    final places = [('$beside$sep$_runtime', '$beside$sep$_model')];
    // During development and tests the files sit in third_party/.
    var folder = Directory.current;
    for (var i = 0; i < 6; i++) {
      final third = '${folder.path}${sep}third_party$sep';
      places.add((
        '${third}onnxruntime$sep$_runtime',
        '${third}depth$sep$_model',
      ));
      folder = folder.parent;
    }
    for (final (runtime, model) in places) {
      if (File(runtime).existsSync() && File(model).existsSync()) {
        _foundRuntime = runtime;
        _foundModel = model;
        return true;
      }
    }
    return false;
  }

  /// Whether the runtime and the model are here to use.
  static bool get available => _locate();

  static Future<DepthReader>? _shared;

  /// The one reader the app uses; the model is loaded the first time.
  static Future<DepthReader> shared() async {
    final made = _shared ??= start();
    try {
      final reader = await made;
      if (!reader._dead) return reader;
    } catch (_) {
      if (_shared == made) _shared = null;
      rethrow;
    }
    if (_shared == made) _shared = null;
    return shared();
  }

  static Future<DepthReader> start({
    int detail = depthDetail,
    int? threads,
  }) async {
    if (!_locate()) {
      throw const MediaException('The depth model is not installed.');
    }
    final port = ReceivePort();
    final reader = DepthReader._(port);
    port.listen(reader._receive);
    reader._isolate = await Isolate.spawn(
      _work,
      (
        port.sendPort,
        _foundRuntime!,
        _foundModel!,
        detail,
        // Half the threads: the rest are for painting and encoding.
        threads ?? (Platform.numberOfProcessors ~/ 2).clamp(1, 8),
      ),
      onError: port.sendPort,
      onExit: port.sendPort,
    );
    try {
      reader._send = await reader._ready.future;
    } catch (_) {
      reader.close();
      rethrow;
    }
    return reader;
  }

  final ReceivePort _port;
  final _ready = Completer<SendPort>();
  final _waiting = Queue<Completer<DepthMap>>();
  late final Isolate _isolate;
  SendPort? _send;
  var _dead = false;

  static const _stopped = MediaException('Depth reading stopped unexpectedly.');

  /// Calls may overlap; they are answered in order.
  Future<DepthMap> read(RawFrame picture) {
    if (_dead) return Future.error(_stopped);
    final done = Completer<DepthMap>();
    _waiting.add(done);
    _send!.send((
      TransferableTypedData.fromList([picture.rgba]),
      picture.width,
      picture.height,
    ));
    return done.future;
  }

  void _receive(Object? message) {
    switch (message) {
      case SendPort port:
        _ready.complete(port);
      case (TransferableTypedData near, int width, int height):
        _waiting.removeFirst().complete(
          DepthMap(near.materialize().asUint8List(), width, height),
        );
      case String problem when !_ready.isCompleted:
        _ready.completeError(MediaException(problem));
      case String problem:
        _waiting.removeFirst().completeError(MediaException(problem));
      default: // An uncaught error or the thread exiting.
        _fail();
    }
  }

  void _fail() {
    _dead = true;
    if (!_ready.isCompleted) _ready.completeError(_stopped);
    while (_waiting.isNotEmpty) {
      _waiting.removeFirst().completeError(_stopped);
    }
  }

  /// Lets go of the model and its memory, once any reading under way is done.
  void close() {
    _port.close();
    final send = _send;
    if (send != null) {
      send.send(null);
    } else {
      _isolate.kill(priority: Isolate.beforeNextEvent);
    }
    _fail();
  }
}

void _work((SendPort, String, String, int, int) start) {
  final (reply, runtime, model, detail, threads) = start;
  final _Session session;
  try {
    session = _Session(runtime, model, threads);
  } catch (error) {
    reply.send('The depth model could not be started: $error');
    return;
  }
  final inbox = ReceivePort();
  reply.send(inbox.sendPort);
  inbox.listen((message) {
    if (message == null) {
      session.release();
      inbox.close();
      return;
    }
    final (data, width, height) =
        message as (TransferableTypedData, int, int);
    try {
      final map = session.read(
        RawFrame(data.materialize().asUint8List(), width, height),
        detail,
      );
      reply.send((
        TransferableTypedData.fromList([map.near]),
        map.width,
        map.height,
      ));
    } catch (error) {
      reply.send('Depth could not be read: $error');
    }
  });
}

typedef _Status = Pointer<Void>;
typedef _Out = Pointer<Pointer<Void>>;

/// The few parts of the ONNX Runtime C interface used here. Its functions are
/// a table; the numbers are each one's place in it, taken from the header of
/// version 1.28 and fixed for good once published.
class _Session {
  _Session(String runtime, String model, int threads) {
    final library = DynamicLibrary.open(runtime);
    final base = library
        .lookupFunction<
          Pointer<Pointer<Void>> Function(),
          Pointer<Pointer<Void>> Function()
        >('OrtGetApiBase')();
    final getApi = base.value
        .cast<NativeFunction<_Out Function(Uint32)>>()
        .asFunction<_Out Function(int)>();
    _api = getApi(28);
    if (_api == nullptr) throw StateError('This runtime is too old.');

    _message = _at(2)
        .cast<NativeFunction<Pointer<Utf8> Function(_Status)>>()
        .asFunction<Pointer<Utf8> Function(_Status)>();
    _releaseStatus = _release(93);
    _releaseValue = _release(96);
    _releaseShape = _release(99);
    _run = _at(9)
        .cast<
          NativeFunction<
            _Status Function(
              Pointer<Void>,
              Pointer<Void>,
              Pointer<Pointer<Utf8>>,
              _Out,
              Size,
              Pointer<Pointer<Utf8>>,
              Size,
              _Out,
            )
          >
        >()
        .asFunction<
          _Status Function(
            Pointer<Void>,
            Pointer<Void>,
            Pointer<Pointer<Utf8>>,
            _Out,
            int,
            Pointer<Pointer<Utf8>>,
            int,
            _Out,
          )
        >();
    _tensor = _at(49)
        .cast<
          NativeFunction<
            _Status Function(
              Pointer<Void>,
              Pointer<Void>,
              Size,
              Pointer<Int64>,
              Size,
              Int32,
              _Out,
            )
          >
        >()
        .asFunction<
          _Status Function(
            Pointer<Void>,
            Pointer<Void>,
            int,
            Pointer<Int64>,
            int,
            int,
            _Out,
          )
        >();
    _data = _get(51);
    _shape = _get(65);
    _dimensionCount = _at(61)
        .cast<NativeFunction<_Status Function(Pointer<Void>, Pointer<Size>)>>()
        .asFunction<_Status Function(Pointer<Void>, Pointer<Size>)>();
    _dimensions = _at(62)
        .cast<
          NativeFunction<_Status Function(Pointer<Void>, Pointer<Int64>, Size)>
        >()
        .asFunction<_Status Function(Pointer<Void>, Pointer<Int64>, int)>();

    final createEnv = _at(3)
        .cast<NativeFunction<_Status Function(Int32, Pointer<Utf8>, _Out)>>()
        .asFunction<_Status Function(int, Pointer<Utf8>, _Out)>();
    // Microsoft's Windows build reports usage unless told not to.
    final quiet = _at(6)
        .cast<NativeFunction<_Status Function(Pointer<Void>)>>()
        .asFunction<_Status Function(Pointer<Void>)>();
    final createOptions = _at(10)
        .cast<NativeFunction<_Status Function(_Out)>>()
        .asFunction<_Status Function(_Out)>();
    final setLevel = _set(23);
    final setThreads = _set(24);
    final createSession = _at(7)
        .cast<
          NativeFunction<
            _Status Function(Pointer<Void>, Pointer<Utf16>, Pointer<Void>, _Out)
          >
        >()
        .asFunction<
          _Status Function(Pointer<Void>, Pointer<Utf16>, Pointer<Void>, _Out)
        >();
    final createMemory = _at(69)
        .cast<NativeFunction<_Status Function(Int32, Int32, _Out)>>()
        .asFunction<_Status Function(int, int, _Out)>();

    using((arena) {
      final out = arena<Pointer<Void>>();
      // 3: only errors are logged.
      _check(createEnv(3, 'ascii_studio'.toNativeUtf8(allocator: arena), out));
      final env = _env = out.value;
      _check(quiet(env));
      _check(createOptions(out));
      final options = out.value;
      // 99: every optimisation.
      _check(setLevel(options, 99));
      _check(setThreads(options, threads));
      _check(
        createSession(
          env,
          model.toNativeUtf16(allocator: arena),
          options,
          out,
        ),
      );
      _session = out.value;
      _release(100)(options);
      _check(createMemory(1, 0, out));
      _memory = out.value;
    });
  }

  late final _Out _api;
  late final Pointer<Void> _env, _session, _memory;
  late final Pointer<Utf8> Function(_Status) _message;
  late final void Function(Pointer<Void>) _releaseStatus,
      _releaseValue,
      _releaseShape;
  late final _Status Function(
    Pointer<Void>,
    Pointer<Void>,
    Pointer<Pointer<Utf8>>,
    _Out,
    int,
    Pointer<Pointer<Utf8>>,
    int,
    _Out,
  )
  _run;
  late final _Status Function(
    Pointer<Void>,
    Pointer<Void>,
    int,
    Pointer<Int64>,
    int,
    int,
    _Out,
  )
  _tensor;
  late final _Status Function(Pointer<Void>, _Out) _data, _shape;
  late final _Status Function(Pointer<Void>, Pointer<Size>) _dimensionCount;
  late final _Status Function(Pointer<Void>, Pointer<Int64>, int) _dimensions;

  Pointer<Void> _at(int place) => (_api + place).value;

  void Function(Pointer<Void>) _release(int place) => _at(place)
      .cast<NativeFunction<Void Function(Pointer<Void>)>>()
      .asFunction<void Function(Pointer<Void>)>();

  _Status Function(Pointer<Void>, int) _set(int place) => _at(place)
      .cast<NativeFunction<_Status Function(Pointer<Void>, Int32)>>()
      .asFunction<_Status Function(Pointer<Void>, int)>();

  _Status Function(Pointer<Void>, _Out) _get(int place) => _at(place)
      .cast<NativeFunction<_Status Function(Pointer<Void>, _Out)>>()
      .asFunction<_Status Function(Pointer<Void>, _Out)>();

  void _check(_Status status) {
    if (status == nullptr) return;
    final text = _message(status).toDartString();
    _releaseStatus(status);
    throw StateError(text);
  }

  void release() {
    _release(95)(_session);
    _release(94)(_memory);
    _release(92)(_env);
  }

  DepthMap read(RawFrame picture, int detail) {
    // The model takes sides that are multiples of 14.
    final scale = detail / max(picture.width, picture.height);
    final width = max(1, (picture.width * scale / 14).round()) * 14;
    final height = max(1, (picture.height * scale / 14).round()) * 14;
    final count = width * height * 3;

    return using((arena) {
      final input = arena<Float>(count);
      _fill(input.asTypedList(count), picture, width, height);
      final shape = arena<Int64>(4);
      shape.asTypedList(4).setAll(0, [1, 3, height, width]);
      final value = arena<Pointer<Void>>();
      // 1: 32-bit floating point.
      _check(
        _tensor(_memory, input.cast(), count * 4, shape, 4, 1, value),
      );

      final inputName = arena<Pointer<Utf8>>()
        ..value = 'pixel_values'.toNativeUtf8(allocator: arena);
      final outputName = arena<Pointer<Utf8>>()
        ..value = 'predicted_depth'.toNativeUtf8(allocator: arena);
      final output = arena<Pointer<Void>>()..value = nullptr;
      try {
        _check(
          _run(
            _session,
            nullptr,
            inputName,
            value,
            1,
            outputName,
            1,
            output,
          ),
        );
        final info = arena<Pointer<Void>>();
        _check(_shape(output.value, info));
        final sizes = arena<Size>();
        _check(_dimensionCount(info.value, sizes));
        final dimensions = arena<Int64>(sizes.value);
        _check(_dimensions(info.value, dimensions, sizes.value));
        final rows = dimensions[sizes.value - 2];
        final columns = dimensions[sizes.value - 1];
        _releaseShape(info.value);

        final data = arena<Pointer<Void>>();
        _check(_data(output.value, data));
        return DepthMap.fromScores(
          data.value.cast<Float>().asTypedList(rows * columns),
          columns,
          rows,
        );
      } finally {
        _releaseValue(value.value);
        if (output.value != nullptr) _releaseValue(output.value);
      }
    });
  }

  /// The picture shrunk by averaging, one colour plane after another, scaled
  /// the way the model was trained.
  void _fill(Float32List into, RawFrame picture, int width, int height) {
    const mean = [0.485, 0.456, 0.406];
    const spread = [0.229, 0.224, 0.225];
    final src = picture.rgba;
    final plane = width * height;
    for (var y = 0; y < height; y++) {
      final top = y * picture.height ~/ height;
      final bottom = max(top + 1, (y + 1) * picture.height ~/ height);
      for (var x = 0; x < width; x++) {
        final left = x * picture.width ~/ width;
        final right = max(left + 1, (x + 1) * picture.width ~/ width);
        var r = 0, g = 0, b = 0;
        for (var sy = top; sy < bottom; sy++) {
          var i = (sy * picture.width + left) * 4;
          for (var sx = left; sx < right; sx++, i += 4) {
            r += src[i];
            g += src[i + 1];
            b += src[i + 2];
          }
        }
        final n = (bottom - top) * (right - left) * 255.0;
        final at = y * width + x;
        into[at] = (r / n - mean[0]) / spread[0];
        into[plane + at] = (g / n - mean[1]) / spread[1];
        into[plane * 2 + at] = (b / n - mean[2]) / spread[2];
      }
    }
  }
}
