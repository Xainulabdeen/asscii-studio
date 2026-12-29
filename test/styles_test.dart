@TestOn('windows || mac-os || linux')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui';

import 'package:ascii_studio/engine/ascii_renderer.dart';
import 'package:ascii_studio/engine/comic.dart';
import 'package:ascii_studio/engine/cyber.dart';
import 'package:ascii_studio/engine/depth.dart';
import 'package:ascii_studio/engine/outlines.dart';
import 'package:ascii_studio/engine/retro.dart';
import 'package:ascii_studio/engine/tween.dart';
import 'package:ascii_studio/media/addon_library_native.dart';
import 'package:ascii_studio/media/depth_native.dart';
import 'package:ascii_studio/media/ffmpeg.dart';
import 'package:ascii_studio/media/media_native.dart';
import 'package:ascii_studio/project/project.dart';
import 'package:ascii_studio/studio_controller.dart';
import 'package:flutter_test/flutter_test.dart';

Duration s(num seconds) => Duration(milliseconds: (seconds * 1000).round());

/// Styles and uploaded add-ons, run on the real engine with generated files.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory temp;
  late String footage, card, onBlack, onGreen, seeThrough;
  final engine = Ffmpeg.find();

  String path(String name) => '${temp.path}${Platform.pathSeparator}$name';

  Future<void> make(List<String> arguments) async {
    final made = await Process.run(engine.ffmpeg, [
      '-v', 'error', '-y',
      ...arguments,
    ]);
    expect(made.exitCode, 0, reason: '${made.stderr}');
  }

  setUpAll(() async {
    temp = await Directory.systemTemp.createTemp('ascii_styles_');
    footage = path('footage.mp4');
    card = path('grey.png');
    onBlack = path('spark on black.gif');
    onGreen = path('green screen.mp4');
    seeThrough = path('see through.webm');
    final h264 = await engine.encoder();
    await make([
      '-f', 'lavfi', '-i', 'testsrc2=size=640x360:rate=24',
      '-t', '2', '-c:v', h264, '-pix_fmt', 'yuv420p', '-b:v', '8M', footage,
    ]);
    await make([
      '-f', 'lavfi', '-i', 'color=c=0x808080:s=640x360',
      '-frames:v', '1', card,
    ]);
    // A red square in the middle of black, of green and of nothing.
    await make([
      '-f', 'lavfi', '-i', 'color=c=black:s=200x200:r=12',
      '-vf', 'drawbox=x=50:y=50:w=100:h=100:color=red:t=fill',
      '-t', '2', onBlack,
    ]);
    await make([
      '-f', 'lavfi', '-i', 'color=c=0x00d000:s=200x200:r=24',
      '-vf', 'drawbox=x=50:y=50:w=100:h=100:color=red:t=fill',
      '-t', '3', '-c:v', h264, '-pix_fmt', 'yuv420p', onGreen,
    ]);
    await make([
      '-f', 'lavfi', '-i', 'color=c=red@1.0:s=200x200:r=24,format=rgba',
      '-vf', "geq=r='255':g='0':b='0':"
          "a='if(between(X,50,149)*between(Y,50,149),255,0)'",
      '-t', '2', '-c:v', 'libvpx-vp9', '-pix_fmt', 'yuva420p', seeThrough,
    ]);
  });

  // Decoders the last test stopped can take a moment to let go of files.
  tearDownAll(() async {
    for (var tries = 0; ; tries++) {
      try {
        await temp.delete(recursive: true);
        return;
      } on FileSystemException {
        if (tries == 40) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
    }
  });

  var libraries = 0;
  Future<StudioController> open(String file, {AddonLibrary? library}) async {
    final studio = StudioController(
      library: library ?? AddonLibrary(root: path('library${libraries++}')),
    );
    addTearDown(studio.dispose);
    await studio.openPath(file);
    expect(studio.project.clips, hasLength(1), reason: '${studio.message}');
    return studio;
  }

  Future<RawFrame> frameOf(StudioController studio, int number) =>
      videoFrameAt(
        studio.rendered!.path,
        Duration(
          microseconds: number == 0
              ? 0
              : (number - 0.25) * 1e6 ~/ studio.project.fps,
        ),
        total: studio.project.outputLength,
        width: studio.project.frameSize.width,
        height: studio.project.frameSize.height,
      );

  List<int> at(RawFrame frame, double x, double y) {
    final i =
        ((y * frame.height).floor() * frame.width + (x * frame.width).floor()) *
        4;
    return frame.rgba.sublist(i, i + 3);
  }

  double difference(List<int> a, List<int> b) {
    var total = 0;
    for (var i = 0; i < a.length; i += 4) {
      for (var c = 0; c < 3; c++) {
        total += (a[i + c] - b[i + c]).abs();
      }
    }
    return total / (a.length / 4 * 3);
  }

  test('uploads are kept, their backdrops recognised, and can be removed',
      () async {
    final root = path('kept');
    final library = AddonLibrary(root: root);
    final black = await library.add(onBlack, 'spark on black.gif');
    final green = await library.add(onGreen, 'green screen.mp4');
    final clear = await library.add(seeThrough, 'see through.webm');
    expect(black.blend, AddonBlend.glow);
    expect(green.blend, AddonBlend.green);
    expect(clear.blend, AddonBlend.normal);
    expect(black.name, 'spark on black');
    expect((black.width, black.height), (200, 200));
    expect(black.length.inMilliseconds, closeTo(2000, 150));
    expect(green.length.inMilliseconds, closeTo(3000, 150));

    final later = AddonLibrary(root: root);
    await later.load();
    expect([for (final a in later.items) a.name], [
      'spark on black',
      'green screen',
      'see through',
    ]);
    await later.remove(later.items.first);
    expect(File(black.file).existsSync(), isFalse);
    expect(File(onBlack).existsSync(), isTrue);
    final again = AddonLibrary(root: root);
    await again.load();
    expect(again.items, hasLength(2));
  }, timeout: const Timeout(Duration(minutes: 3)));

  // The neon style with nothing that moves colours about, so red stays red.
  const still = CyberSettings(
    colour: 0,
    split: 0,
    glitch: 0,
    shards: 0,
    invert: 0,
    glow: 0,
  );
  // The comic look with nothing drawn around whatever stands in front: an
  // add-on counts as in front, and would be given paper and light of its own.
  const unmoved = ComicSettings(
    glitch: 0,
    shift: 0,
    rim: 0,
    cutouts: 0,
    sketch: 0,
  );
  for (final style in [
    VideoStyle.ascii,
    VideoStyle.comic,
    VideoStyle.retro,
    VideoStyle.cyberpunk,
  ]) {
    test('${style.name}: each kind of upload is exported without its backdrop',
        () async {
      final studio = await open(card);
      studio.chooseStyle(style);
      studio.updateComic(unmoved);
      studio.updateCyber(still);
      studio.edit((p) => p.copyWith(resolution: 854));
      studio.trimClip(studio.project.clips.single.id, end: s(1));

      var place = 0.2;
      for (final file in [onBlack, onGreen, seeThrough]) {
        await studio.addUpload(file, file.split(Platform.pathSeparator).last);
        studio.seek(Duration.zero);
        studio.placeAddon(
          studio.library.items.last,
          at: Offset(place, 0.5),
        );
        place += 0.3;
      }
      expect(studio.project.layers, hasLength(3));

      await studio.render();
      expect(studio.rendered, isNotNull, reason: '${studio.message}');
      final frame = await frameOf(studio, 12);
      // Each square is 40 % of the height, centred on its place.
      final bare = await open(card);
      bare.chooseStyle(style);
      bare.updateComic(unmoved);
      bare.updateCyber(still);
      bare.edit((p) => p.copyWith(resolution: 854));
      bare.trimClip(bare.project.clips.single.id, end: s(1));
      await bare.render();
      final plain = await frameOf(bare, 12);

      for (final x in [0.2, 0.5, 0.8]) {
        // Averaged over a patch, past characters and print dots.
        List<double> patch(RawFrame f, double cx, double cy) {
          final sum = [0.0, 0.0, 0.0];
          for (var i = -6; i <= 6; i++) {
            for (var j = -6; j <= 6; j++) {
              final p = at(f, cx + i / 854, cy + j / 480);
              for (var c = 0; c < 3; c++) {
                sum[c] += p[c] / 169;
              }
            }
          }
          return sum;
        }

        final middle = patch(frame, x, 0.5);
        final before = patch(plain, x, 0.5);
        expect(
          middle[0] - middle[1],
          greaterThan(before[0] - before[1] + 25),
          reason: 'red square at $x',
        );
        // The backdrop around it is gone: it looks as if nothing were there.
        final edge = patch(frame, x, 0.5 - 0.17);
        final was = patch(plain, x, 0.5 - 0.17);
        for (var c = 0; c < 3; c++) {
          expect(edge[c], closeTo(was[c], 14), reason: 'backdrop at $x');
        }
      }
    }, timeout: const Timeout(Duration(minutes: 3)));
  }

  test('comic: the export matches the preview and holds pictures on twos',
      () async {
    final studio = await open(footage);
    studio.chooseStyle(VideoStyle.comic);
    studio.edit((p) => p.copyWith(resolution: 854, fps: 24));
    studio.updateComic(const ComicSettings(onTwos: true));
    studio.seek(Duration.zero);
    for (var i = 0; i < 200 && studio.preview == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
    await Future<void>.delayed(const Duration(seconds: 1));
    final preview = (await studio.preview!.toByteData())!.buffer.asUint8List();

    await studio.render();
    expect(studio.rendered!.frames, 48, reason: '${studio.message}');
    final frames = [
      for (var i = 0; i < 3; i++) (await frameOf(studio, i)).rgba,
    ];
    final error = difference(preview, frames[0]);
    final held = difference(frames[0], frames[1]);
    final moved = difference(frames[1], frames[2]);
    // ignore: avoid_print
    print('COMIC preview error $error, held $held, next picture $moved');
    expect(error, lessThan(12));
    expect(held, lessThan(moved / 2));

    studio.updateComic(const ComicSettings(onTwos: false));
    await studio.render();
    expect(
      difference(
        (await frameOf(studio, 0)).rgba,
        (await frameOf(studio, 1)).rgba,
      ),
      greaterThan(held * 2),
    );
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('comic: playback keeps going', () async {
    final studio = await open(footage);
    studio.chooseStyle(VideoStyle.comic);
    await studio.addUpload(onBlack, 'spark.gif');
    studio.placeAddon(studio.library.items.single);
    // Play is pressed once the picture is up, as a person would.
    for (var i = 0; i < 200 && studio.preview == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
    await Future<void>.delayed(const Duration(seconds: 2));
    var pictures = 0;
    Object? last;
    studio.addListener(() {
      if (studio.preview != last) {
        last = studio.preview;
        pictures++;
      }
    });
    // Adding moved the playhead on, to show the add-on.
    studio.seek(Duration.zero);
    studio.togglePlay();
    // The threads that draw playback take a moment to start.
    for (var i = 0; i < 400 && studio.position == Duration.zero; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    expect(studio.playing, isTrue, reason: '${studio.message}');
    // ignore: avoid_print
    print(
      'COMIC PLAYBACK drew $pictures pictures and reached '
      '${studio.position.inMilliseconds} ms in 1500 ms',
    );
    expect(studio.position.inMilliseconds, inInclusiveRange(1000, 1900));
    expect(pictures, greaterThan(8));
    studio.togglePlay();
  }, timeout: const Timeout(Duration(minutes: 2)));

  /// A lit ball on a striped wall, and a depth map that says so.
  (RawFrame, DepthMap) ball() {
    const w = 320, h = 180;
    final picture = RawFrame(Uint8List(w * h * 4), w, h);
    final near = Uint8List(w * h);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final dx = x - 160, dy = y - 100;
        final on = dx * dx + dy * dy < 55 * 55;
        final light = on
            ? (230 - (dx + 55) * 1.6).round().clamp(20, 240)
            : 60 + (x ~/ 20 % 2) * 90 + y ~/ 4;
        near[y * w + x] = on ? 230 : 30;
        picture.rgba.setAll((y * w + x) * 4, [
          light,
          on ? light * 2 ~/ 3 : light,
          on ? light ~/ 2 : min(255, light + 40),
          255,
        ]);
      }
    }
    return (picture, DepthMap(near, w, h));
  }

  test('comic: every control tells, and older projects still open', () {
    final (picture, depth) = ball();
    Uint8List paint(ComicSettings settings, int tick) => Uint8List.fromList(
      settings.painter(320, 180).paint(picture, tick, depth).rgba,
    );
    const plain = ComicSettings();
    final ticks = [for (var tick = 0; tick < 96; tick += 6) tick];
    final base = [for (final tick in ticks) paint(plain, tick)];
    for (final (name, next) in [
      ('palette', plain.copyWith(palette: ComicPalette.sky)),
      ('colour', plain.copyWith(colour: 0)),
      ('shapes', plain.copyWith(shapes: 1)),
      ('ink', plain.copyWith(ink: 0)),
      ('dots', plain.copyWith(dots: 0)),
      ('depth', plain.copyWith(depth: 0)),
      ('rim', plain.copyWith(rim: 0)),
      ('cutouts', plain.copyWith(cutouts: 0)),
      ('sketch', plain.copyWith(sketch: 0)),
      ('shift', plain.copyWith(shift: 1)),
      ('glitch', plain.copyWith(glitch: 1)),
    ]) {
      var changed = 0;
      for (var i = 0; i < ticks.length; i++) {
        final out = paint(next, ticks[i]);
        for (var o = 0; o < out.length; o++) {
          if (out[o] != base[i][o]) changed++;
        }
      }
      expect(changed, greaterThan(500), reason: name);
      expect(ComicSettings.fromJson(next.toJson()).toJson(), next.toJson());
    }
    final old = {'palette': 'punk', 'paint': 0.3};
    expect(
      ComicSettings.fromJson(old).toJson(),
      plain.copyWith(palette: ComicPalette.punk).toJson(),
    );
    expect(plain.usesDepth, isTrue);
    expect(plain.swayAt(24), greaterThan(0.005));
    expect(plain.copyWith(drift: 0).swayAt(24), 0);
  });

  test('comic: the subject is lit at its edges, and frames stay independent', () {
    final (picture, depth) = ball();
    const calm = ComicSettings(
      shift: 0,
      glitch: 0,
      sketch: 0,
      cutouts: 0,
      rim: 1,
    );
    final painter = calm.painter(320, 180);
    final layered = Uint8List.fromList(painter.paint(picture, 0, depth).rgba);
    // Whether the row through the ball has a pixel of one rim light.
    bool lit(int from, int to, bool Function(int red, int green) like) => [
      for (var x = from; x < to; x++) (100 * 320 + x) * 4,
    ].any((at) => like(layered[at], layered[at + 1]));

    // Pink just inside the right edge, cyan just inside the left one.
    expect(lit(206, 220, (r, g) => r > 220 && g < 90), isTrue);
    expect(lit(100, 114, (r, g) => r < 90 && g > 180), isTrue);
    expect(lit(140, 180, (r, g) => r < 90 && g > 180), isFalse);
    // Without depth there is no rim, and nothing is left over from before.
    final flat = painter.paint(picture, 0).rgba;
    expect(flat, calm.painter(320, 180).paint(picture, 0).rgba);
    expect(flat, isNot(layered));
    expect(painter.paint(picture, 0, depth).rgba, layered);
  });

  /// A lit square on a shaded, speckled ground, its left edge at [at].
  RawFrame square(int at) {
    const w = 320, h = 180;
    final picture = RawFrame(Uint8List(w * h * 4), w, h);
    final speckle = Random(4);
    final ground = [for (var i = 0; i < w * h; i++) 40 + speckle.nextInt(50)];
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final on = x >= at && x < at + 64 && y >= 60 && y < 124;
        // The square's own pattern travels with it.
        final grey = on
            ? 150 + ((x - at) ~/ 7 * 37 + y ~/ 7 * 53) % 100
            : ground[y * w + x];
        picture.rgba.setAll((y * w + x) * 4, [grey, grey, grey, 255]);
      }
    }
    return picture;
  }

  test('a picture between two has things moved part of the way', () {
    final a = square(100), b = square(124);
    double wrong(Uint8List out, RawFrame truth) {
      var sum = 0;
      for (var i = 0; i < out.length; i += 4) {
        sum += (out[i] - truth.rgba[i]).abs();
      }
      return sum / (out.length / 4);
    }

    for (final (t, at) in [(0.5, 112), (0.25, 106), (0.75, 118)]) {
      final made = between(a, b, t);
      final truth = square(at);
      final repeated = wrong(a.rgba, truth);
      // ignore: avoid_print
      print('TWEEN $t: off by ${wrong(made, truth)}, a repeat by $repeated');
      expect(wrong(made, truth), lessThan(repeated / 4), reason: '$t');
    }
  });

  test('footage with fewer frames than the video is filled in', () async {
    Future<List<RawFrame>> read(int fps, double speed, int count) =>
        videoFrames(
          footage,
          start: Duration.zero,
          speed: speed,
          fps: fps,
          width: 320,
          height: 180,
          count: count,
        ).toList();

    final own = await read(24, 1, 24);
    expect(own, hasLength(24));
    expect(own.where((f) => f.from != null), isEmpty);

    // 24 pictures a second become 60: two in every five are the footage's.
    final smooth = await read(60, 1, 60);
    expect(smooth, hasLength(60));
    expect(smooth[0].rgba, own[0].rgba);
    expect(smooth[5].rgba, own[2].rgba);
    var repeats = 0;
    for (var i = 1; i < smooth.length; i++) {
      if (difference(smooth[i - 1].rgba, smooth[i].rgba) == 0) repeats++;
    }
    expect(repeats, 0);
    // Depth is read from the footage's own pictures.
    expect(identical(smooth[1].basis, smooth[0]), isTrue);

    // Slow motion is filled in the same way.
    final slow = await read(24, 0.5, 24);
    expect(slow, hasLength(24));
    expect(slow.where((f) => f.from != null), isNotEmpty);
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('traced shapes fill what they outline, and leave holes open', () {
    final grid = Uint8List(40 * 40);
    for (var y = 5; y < 35; y++) {
      for (var x = 5; x < 35; x++) {
        final hole = x >= 15 && x < 25 && y >= 15 && y < 25;
        if (!hole) grid[y * 40 + x] = 200;
      }
    }
    final outlines = Outlines(40, 40)..trace(grid, 128, slack: 1, least: 4);
    final cover = Uint8List(80 * 80);
    outlines.fill(cover, 80, 80);
    expect(cover[20 * 80 + 20], 254);
    expect(cover[40 * 80 + 40], 0);
    expect(cover[4 * 80 + 4], 0);
    expect(cover.where((c) => c > 127).length, (60 * 60) - (20 * 20));
  });

  test('retro: the export matches the preview, and every control tells',
      () async {
    final studio = await open(footage);
    studio.chooseStyle(VideoStyle.retro);
    studio.edit((p) => p.copyWith(resolution: 854, fps: 24));
    studio.seek(Duration.zero);
    Future<Uint8List> preview() async {
      await Future<void>.delayed(const Duration(milliseconds: 900));
      return (await studio.preview!.toByteData())!.buffer.asUint8List();
    }

    for (var i = 0; i < 200 && studio.preview == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
    var shown = await preview();
    await studio.render();
    expect(studio.rendered!.frames, 48, reason: '${studio.message}');
    final error = difference(shown, (await frameOf(studio, 0)).rgba);
    // ignore: avoid_print
    print('RETRO preview error $error');
    expect(error, lessThan(12));

    const plain = RetroSettings();
    for (final (name, next) in [
      ('look', plain.copyWith(look: RetroLook.night)),
      ('pixels', plain.copyWith(pixels: 1)),
      ('flat', plain.copyWith(flat: 0)),
      ('colour', plain.copyWith(colour: 0)),
      ('dither', plain.copyWith(dither: 1)),
      ('poly', plain.copyWith(poly: 0)),
      ('soft', plain.copyWith(soft: 1)),
      ('scanlines', plain.copyWith(scanlines: 1)),
    ]) {
      studio.updateRetro(plain);
      shown = await preview();
      studio.updateRetro(next);
      expect(difference(shown, await preview()), greaterThan(0.2),
          reason: name);
      final kept = RetroSettings.fromJson(next.toJson());
      expect(kept.toJson(), next.toJson());
    }
    // A project saved before the polygon control still opens.
    final old = plain.toJson()..remove('poly');
    expect(RetroSettings.fromJson(old).poly, plain.poly);
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('retro: playback keeps going', () async {
    final studio = await open(footage);
    studio.chooseStyle(VideoStyle.retro);
    var pictures = 0;
    Object? last;
    studio.addListener(() {
      if (studio.preview != last) {
        last = studio.preview;
        pictures++;
      }
    });
    studio.togglePlay();
    // The threads that draw playback take a moment to start.
    for (var i = 0; i < 400 && studio.position == Duration.zero; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    expect(studio.playing, isTrue, reason: '${studio.message}');
    // ignore: avoid_print
    print(
      'RETRO PLAYBACK drew $pictures pictures and reached '
      '${studio.position.inMilliseconds} ms in 1500 ms',
    );
    expect(studio.position.inMilliseconds, inInclusiveRange(1000, 1900));
    expect(pictures, greaterThan(8));
    studio.togglePlay();
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('cyberpunk: the export matches the preview, and every control tells',
      () async {
    final studio = await open(footage);
    studio.chooseStyle(VideoStyle.cyberpunk);
    studio.edit((p) => p.copyWith(resolution: 854, fps: 24));
    studio.seek(Duration.zero);
    Future<Uint8List> preview() async {
      await Future<void>.delayed(const Duration(milliseconds: 900));
      return (await studio.preview!.toByteData())!.buffer.asUint8List();
    }

    for (var i = 0; i < 200 && studio.preview == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
    var shown = await preview();
    await studio.render();
    expect(studio.rendered!.frames, 48, reason: '${studio.message}');
    final error = difference(shown, (await frameOf(studio, 0)).rgba);
    // ignore: avoid_print
    print('CYBERPUNK preview error $error');
    expect(error, lessThan(12));

    const plain = CyberSettings();
    for (final (name, next) in [
      ('look', plain.copyWith(look: CyberLook.solar)),
      ('colour', plain.copyWith(colour: 0)),
      ('shadows', plain.copyWith(shadows: 0)),
      ('cel', plain.copyWith(cel: 0)),
      ('ink', plain.copyWith(ink: 0)),
      ('glow', plain.copyWith(glow: 0)),
      ('split', plain.copyWith(split: 1)),
      ('shards', plain.copyWith(shards: 1)),
      ('echo', plain.copyWith(echo: 1)),
      ('scanlines', plain.copyWith(scanlines: 1)),
      ('negative', plain.copyWith(negative: true)),
      ('depth', plain.copyWith(depth: 0)),
      ('show depth', plain.copyWith(showDepth: true)),
    ]) {
      studio.updateCyber(plain);
      shown = await preview();
      studio.updateCyber(next);
      expect(difference(shown, await preview()), greaterThan(0.2),
          reason: name);
      final kept = CyberSettings.fromJson(next.toJson());
      expect(kept.toJson(), next.toJson());
    }
    // A project saved before the newer controls still opens.
    final old = plain.toJson()
      ..remove('shadows')
      ..remove('depth')
      ..remove('drift')
      ..remove('showDepth');
    expect(CyberSettings.fromJson(old).toJson(), plain.toJson());

    // The exported video reads depth too, not only the preview.
    studio.updateCyber(plain.copyWith(showDepth: true));
    await studio.render();
    final seen = (await frameOf(studio, 12)).rgba;
    var coloured = 0;
    for (var i = 0; i < seen.length; i += 4) {
      coloured += (seen[i] - seen[i + 1]).abs() + (seen[i + 1] - seen[i + 2]).abs();
    }
    expect(coloured / (seen.length / 4), lessThan(8));
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('depth: the model on this PC reads a picture the same way twice',
      () async {
    final picture = await videoFrameAt(
      footage,
      Duration.zero,
      total: s(2),
      width: 640,
      height: 360,
    );
    final reader = await DepthReader.shared();
    final first = await reader.read(picture);
    final again = await reader.read(picture);
    expect(first.width, depthDetail);
    expect(first.height % 14, 0);
    expect(first.near, hasLength(first.width * first.height));
    // Both ends of the scale are used.
    expect(first.near.reduce(min), 0);
    expect(first.near.reduce(max), 255);
    expect(again.near, first.near);
  }, skip: DepthReader.available ? false : 'The depth model is not here.');

  test('cyberpunk: far things are painted apart from near ones', () {
    final picture = RawFrame(Uint8List(256 * 64 * 4), 256, 64);
    for (var i = 0; i < picture.rgba.length; i += 4) {
      picture.rgba.setAll(i, [170, 130, 110, 255]);
    }
    // Near on the left, far on the right.
    final depth = DepthMap(
      Uint8List.fromList([
        for (var i = 0; i < 64 * 16; i++) i % 64 < 32 ? 255 : 0,
      ]),
      64,
      16,
    );
    const calm = CyberSettings(
      glow: 0,
      split: 0,
      glitch: 0,
      shards: 0,
      invert: 0,
      scanlines: 0,
    );
    int light(CyberSettings settings, DepthMap? map, int x) {
      final out = settings.painter(256, 64).paint(picture, 0, map).rgba;
      final at = (32 * 256 + x) * 4;
      return out[at] + out[at + 1] + out[at + 2];
    }

    expect(light(calm, depth, 220), lessThan(light(calm, depth, 40) - 60));
    expect(light(calm, depth, 40), light(calm, null, 40));
    expect(light(calm.copyWith(depth: 0), depth, 220), light(calm, null, 220));
    final shown = calm.copyWith(showDepth: true);
    expect(light(shown, depth, 40), 765);
    expect(light(shown, depth, 220), 0);
  });

  test('a 2.5D move slides the picture and leaves what is beside it', () {
    final picture = RawFrame(Uint8List(256 * 8 * 4), 256, 8);
    for (var i = 0; i < picture.rgba.length; i++) {
      picture.rgba[i] = i % 4 == 3 ? 255 : (i ~/ 4) % 256;
    }
    DepthMap near() =>
        DepthMap(Uint8List(64 * 4)..fillRange(0, 64 * 4, 255), 64, 4);
    final moved = sway(picture, near(), 8, left: 32, right: 224);
    int red(RawFrame f, int x) => f.rgba[(3 * 256 + x) * 4];
    for (final x in [0, 31, 224, 255]) {
      expect(red(moved, x), x, reason: 'beside the picture at $x');
    }
    // Nearness 255 is 115 past the still point, so 115/128 of the reach.
    expect(red(moved, 100), 107);
    expect(red(moved, 223), 223);
    expect(sway(picture, near(), 0, left: 32, right: 224), same(picture));
    expect(const CyberSettings().swayAt(24), greaterThan(0.01));
    expect(const CyberSettings(drift: 0).swayAt(24), 0);
  });

  test('cyberpunk: shadows stay black and lights white in every design', () {
    // Four patches: dim brown, dim blue, near white and pure red.
    const patches = [
      (40, 28, 22),
      (20, 30, 52),
      (236, 238, 240),
      (255, 0, 0),
    ];
    final picture = RawFrame(Uint8List(256 * 64 * 4), 256, 64);
    for (var i = 0; i < picture.rgba.length; i += 4) {
      final (r, g, b) = patches[(i ~/ 4 % 256) ~/ 64];
      picture.rgba.setAll(i, [r, g, b, 255]);
    }
    for (final look in CyberLook.values) {
      final out = CyberSettings(
        look: look,
        glow: 0,
        split: 0,
        glitch: 0,
        shards: 0,
        scanlines: 0,
      ).painter(256, 64).paint(picture, 0).rgba;
      List<int> middle(int patch) {
        final at = (32 * 256 + patch * 64 + 32) * 4;
        return out.sublist(at, at + 3);
      }

      for (final dim in [0, 1]) {
        expect(middle(dim).reduce(max), lessThan(40), reason: look.name);
      }
      expect(middle(2).reduce(min), greaterThan(225), reason: look.name);
      // A strong colour is not mistaken for a shadow.
      expect(middle(3).reduce(max), greaterThan(90), reason: look.name);
    }
  });

  test('cyberpunk: glitches and flashes come and go, the same every time', () {
    final picture = RawFrame(Uint8List(160 * 90 * 4), 160, 90);
    for (var i = 0; i < picture.rgba.length; i++) {
      picture.rgba[i] = i % 4 == 3 ? 255 : (i ~/ 4) % 160;
    }
    // Every turn flashes, and only for three frames of its twenty four.
    final flashing = const CyberSettings(
      glitch: 0,
      shards: 0,
      invert: 1,
    ).painter(160, 90);
    final usual = flashing.paint(picture, 0).rgba;
    for (var tick = 0; tick < 48; tick++) {
      expect(
        difference(usual, flashing.paint(picture, tick).rgba) > 1,
        tick % 24 >= 17 && tick % 24 < 20,
        reason: 'frame $tick',
      );
    }
    final torn = const CyberSettings(glitch: 1).painter(160, 90);
    expect(torn.paint(picture, 7).rgba, torn.paint(picture, 7).rgba);
  });

  test('cyberpunk: playback keeps going', () async {
    final studio = await open(footage);
    studio.chooseStyle(VideoStyle.cyberpunk);
    await studio.addUpload(onBlack, 'spark.gif');
    studio.placeAddon(studio.library.items.single);
    var pictures = 0;
    Object? last;
    studio.addListener(() {
      if (studio.preview != last) {
        last = studio.preview;
        pictures++;
      }
    });
    studio.seek(Duration.zero);
    studio.togglePlay();
    // The threads that draw playback take a moment to start.
    for (var i = 0; i < 400 && studio.position == Duration.zero; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    expect(studio.playing, isTrue, reason: '${studio.message}');
    // ignore: avoid_print
    print(
      'CYBERPUNK PLAYBACK drew $pictures pictures and reached '
      '${studio.position.inMilliseconds} ms in 1500 ms',
    );
    expect(studio.position.inMilliseconds, inInclusiveRange(1000, 1900));
    expect(pictures, greaterThan(8));
    studio.togglePlay();
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('the style and uploads are saved with the project', () async {
    final library = AddonLibrary(root: path('saved'));
    final studio = await open(footage, library: library);
    expect(studio.pickingStyle, isTrue);
    studio.chooseStyle(VideoStyle.comic);
    expect(studio.pickingStyle, isFalse);
    studio.updateComic(const ComicSettings(palette: ComicPalette.punk));
    await studio.addUpload(onBlack, 'spark.gif');
    await studio.addUpload(onGreen, 'green.mp4');
    studio.placeAddon(studio.library.items.first);
    studio.placeAddon(studio.library.items.last);

    final file = path('styled.asciiproj');
    await File(file).writeAsString(jsonEncode(studio.project.toJson()));
    final again = StudioController(library: AddonLibrary(root: path('saved')));
    addTearDown(again.dispose);
    await again.openPath(file);
    expect(again.pickingStyle, isFalse);
    expect(again.project.style, VideoStyle.comic);
    expect(again.project.comic.palette, ComicPalette.punk);
    expect(again.project.layers.whereType<MediaLayer>(), hasLength(2));

    // Removing an upload takes it out of the edit, for good.
    await again.library.load();
    await again.removeUpload(again.library.items.first);
    expect(again.project.layers, hasLength(1));
    again.undo();
    expect(
      again.project.layers.whereType<MediaLayer>().every(
        (l) => File(l.file).existsSync(),
      ),
      isTrue,
    );

    final reopened = StudioController(
      library: AddonLibrary(root: path('saved')),
    );
    addTearDown(reopened.dispose);
    await reopened.openPath(file);
    expect(reopened.project.layers, hasLength(1));
    expect(reopened.message, isNotNull);

    again.newProject();
    await again.openPath(card);
    expect(again.pickingStyle, isTrue, reason: 'a new project asks again');
  }, timeout: const Timeout(Duration(minutes: 3)));
}
