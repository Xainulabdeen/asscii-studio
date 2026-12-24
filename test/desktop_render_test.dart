@TestOn('windows || mac-os || linux')
library;

import 'dart:convert';
import 'dart:io';

import 'package:ascii_studio/engine/ascii_settings.dart';
import 'package:ascii_studio/engine/image_codec.dart';
import 'package:ascii_studio/media/addon_library_native.dart';
import 'package:ascii_studio/media/ffmpeg.dart';
import 'package:ascii_studio/media/media_native.dart';
import 'package:ascii_studio/project/project.dart';
import 'package:ascii_studio/studio_controller.dart';
import 'package:flutter_test/flutter_test.dart';

Duration s(num seconds) => Duration(milliseconds: (seconds * 1000).round());

/// Runs the real engine on generated clips. Needs FFmpeg in third_party/.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory temp;
  late String wide, tall, music, picture;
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
    temp = await Directory.systemTemp.createTemp('ascii_test_');
    wide = path('wide.mp4');
    tall = path('tall.mp4');
    music = path('music.wav');
    picture = path('card.png');
    final h264 = await engine.encoder();
    // Silent sound tracks, so running the tests makes no noise.
    await make([
      '-f', 'lavfi', '-i', 'testsrc2=size=1920x1080:rate=30',
      '-f', 'lavfi', '-i', 'anullsrc=r=44100:cl=stereo',
      '-t', '20',
      '-c:v', h264, '-pix_fmt', 'yuv420p', '-b:v', '12M', '-c:a', 'aac',
      wide,
    ]);
    await make([
      '-f', 'lavfi', '-i', 'testsrc2=size=360x640:rate=25',
      '-t', '4', '-c:v', h264, '-pix_fmt', 'yuv420p', tall,
    ]);
    await make([
      '-f', 'lavfi', '-i', 'sine=frequency=330:sample_rate=44100',
      '-t', '30', music,
    ]);
    await make([
      '-f', 'lavfi', '-i', 'testsrc=size=640x480:rate=1',
      '-frames:v', '1', picture,
    ]);
  });

  tearDownAll(() => temp.delete(recursive: true));

  Future<({Map<String, Map<String, dynamic>> streams, double seconds})> inspect(
    String file,
  ) async {
    final result = await Process.run(engine.ffprobe, [
      '-v', 'error', '-count_packets',
      '-show_entries',
      'stream=codec_type,codec_name,width,height,nb_read_packets'
          ':format=duration',
      '-of', 'json',
      file,
    ]);
    final json = jsonDecode(result.stdout as String) as Map<String, dynamic>;
    return (
      streams: {
        for (final stream in (json['streams'] as List))
          (stream as Map<String, dynamic>)['codec_type'] as String: stream,
      },
      seconds: double.parse((json['format'] as Map)['duration'] as String),
    );
  }

  /// A controller whose add-ons stay away from the person's own.
  StudioController controller() =>
      StudioController(library: AddonLibrary(root: path('library')));

  Future<StudioController> open(List<String> files) async {
    final studio = controller();
    addTearDown(studio.dispose);
    for (final file in files) {
      await studio.openPath(file);
    }
    expect(studio.project.clips, hasLength(files.length));
    return studio;
  }

  Future<void> previewReady(StudioController studio) async {
    for (var i = 0; i < 200 && studio.preview == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
    expect(studio.preview, isNotNull, reason: '${studio.message}');
  }

  test('videos, a picture, music, add-ons and text become one video', () async {
    final studio = await open([wide, tall, picture]);
    await studio.addMusicPath(music, 'music.wav');
    final ids = [for (final c in studio.project.clips) c.id];

    // 2 s of slow motion (4 s), 2 s zoomed, then a 2 s picture.
    studio.trimClip(ids[0], start: s(1), end: s(3));
    studio.changeClip(
      studio.project.clip(ids[0])!.copyWith(speed: 0.5, fadeIn: 1),
    );
    studio.trimClip(ids[1], end: s(2));
    studio.changeClip(
      studio.project.clip(ids[1])!.copyWith(zoom: ZoomMode.zoomIn),
    );
    studio.trimClip(ids[2], end: s(2));
    expect(studio.project.outputLength, s(8));

    var place = 0;
    for (final kind in AddonKind.values) {
      studio.seek(s((place++ % 8) * 0.8));
      studio.addLayer(
        (id, at) => AddonLayer(id: id, kind: kind, at: at, length: s(2)),
      );
    }
    for (final look in TextLook.values) {
      studio.seek(s(place++ % 6));
      studio.addLayer(
        (id, at) => TextLayer(
          id: id,
          text: 'Hello ${look.label}\nsecond line',
          at: at,
          length: s(2),
          look: look,
          motion: TextMotion.values[look.index % TextMotion.values.length],
        ),
      );
    }

    await studio.render();
    expect(studio.rendered, isNotNull, reason: '${studio.message}');
    final out = await inspect(studio.rendered!.path);
    expect(out.streams['video']!['codec_name'], 'h264');
    expect(
      (out.streams['video']!['width'], out.streams['video']!['height']),
      (1280, 720),
    );
    expect(out.streams['video']!['nb_read_packets'], '480'); // 8 s at 60.
    expect(out.streams['audio']!['codec_name'], 'aac');
    expect(out.seconds, closeTo(8, 0.15));
  }, timeout: const Timeout(Duration(minutes: 5)));

  test('a 15 second 1080p export, and a longer one with the limit off',
      () async {
    final studio = await open([wide]);
    studio.edit((p) => p.copyWith(resolution: 1920, fps: 30));
    // Imported trimmed to the limit; stretch it back to the whole file.
    expect(studio.project.outputLength, s(15));
    final clock = Stopwatch()..start();
    await studio.render();
    // ignore: avoid_print
    print(
      'BENCHMARK 450 frames at 1920x1080: ${clock.elapsedMilliseconds} ms '
      'with ${await describeEngine()}',
    );
    expect(studio.rendered!.frames, 450, reason: '${studio.message}');

    studio.trimClip(studio.project.clips.single.id, end: s(20));
    expect(studio.project.outputLength, s(15));
    studio.edit((p) => p.copyWith(short: false, resolution: 854, fps: 24));
    expect(studio.rendered, isNull, reason: 'a change discards the render');
    await studio.render();
    expect(studio.rendered!.frames, 480, reason: '${studio.message}');
    expect((await inspect(studio.rendered!.path)).seconds, closeTo(20, 0.15));
  }, timeout: const Timeout(Duration(minutes: 5)));

  test('undo brings back what was split and deleted', () async {
    final studio = await open([wide]);
    studio.seek(s(4));
    studio.split();
    expect(studio.project.clips, hasLength(2));
    studio.deleteSelected();
    expect(studio.project.clips, hasLength(1));
    expect(studio.project.timelineLength, s(4));
    studio.undo();
    expect(studio.project.clips, hasLength(2));
    studio.undo();
    expect(studio.project.clips, hasLength(1));
    expect(studio.project.timelineLength, s(15));
    studio.redo();
    expect(studio.project.clips, hasLength(2));
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('the preview shows the chosen shape and both views', () async {
    final studio = await open([wide]);
    await previewReady(studio);
    expect((studio.preview!.width, studio.preview!.height), (1280, 720));
    studio.edit((p) => p.copyWith(aspect: Aspect.tall));
    studio.update(const AsciiSettings(columns: 60));
    studio.setShowOriginal(true);
    for (var i = 0; i < 200 && studio.preview?.width != 720; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
    expect((studio.preview!.width, studio.preview!.height), (720, 1280));
    expect(studio.message, isNull);
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('playback runs across clips in step with the sound', () async {
    final studio = await open([wide, tall]);
    studio.trimClip(studio.project.clips[0].id, end: s(1.5));
    studio.seek(Duration.zero);
    var redraws = 0;
    studio.addListener(() => redraws++);
    studio.togglePlay();
    expect(studio.playing, isTrue);
    await Future<void>.delayed(const Duration(seconds: 3));
    expect(studio.playing, isTrue, reason: '${studio.message}');
    expect(studio.position.inMilliseconds, inInclusiveRange(1600, 3100));
    // ignore: avoid_print
    print(
      'PLAYBACK reached ${studio.position.inMilliseconds} ms in 3000 ms '
      'with $redraws redraws',
    );

    studio.togglePlay();
    final stoppedAt = studio.position;
    await Future<void>.delayed(const Duration(milliseconds: 600));
    expect(studio.playing, isFalse);
    expect(studio.position, stoppedAt);

    // Reaching the end stops by itself.
    studio.seek(studio.project.outputLength - s(1));
    studio.togglePlay();
    await Future<void>.delayed(const Duration(seconds: 3));
    expect(studio.playing, isFalse);
    expect(
      studio.position.inMilliseconds,
      greaterThan(studio.project.outputLength.inMilliseconds - 300),
    );
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('a project saved to disk opens again, leaving out lost files', () async {
    final studio = await open([wide, tall]);
    studio.addBlank();
    final gone = path('gone.mp4');
    await File(tall).copy(gone);
    await studio.openPath(gone);
    final file = path('edit.asciiproj');
    await File(file).writeAsString(jsonEncode(studio.project.toJson()));
    // Its timeline pictures may still be being read.
    for (var tries = 0; File(gone).existsSync(); tries++) {
      try {
        await File(gone).delete();
      } on FileSystemException {
        if (tries == 40) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
    }

    final again = controller();
    addTearDown(again.dispose);
    await again.openPath(file);
    expect(again.project.clips, hasLength(3), reason: '${again.message}');
    expect(again.projectName, 'edit');
    expect(again.message, contains('gone.mp4'));
    await previewReady(again);
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('the exported picture matches the preview', () async {
    final studio = await open([wide]);
    // 854 wide leaves partial cells at the edges, the awkward case.
    studio.edit(
      (p) => p.copyWith(
        resolution: 854,
        fps: 30,
        settings: const AsciiSettings(columns: 80),
      ),
    );
    studio.trimClip(studio.project.clips.single.id, end: s(0.5));
    studio.seek(Duration.zero);
    await previewReady(studio);
    await Future<void>.delayed(const Duration(seconds: 1));
    final preview = await studio.preview!.toByteData();
    await studio.render();
    final exported = await videoFrameAt(
      studio.rendered!.path,
      Duration.zero,
      total: s(0.5),
      width: studio.preview!.width,
      height: studio.preview!.height,
    );
    var total = 0;
    for (var i = 0; i < exported.rgba.length; i += 4) {
      for (var c = 0; c < 3; c++) {
        total += (preview!.getUint8(i + c) - exported.rgba[i + c]).abs();
      }
    }
    final meanError = total / (exported.width * exported.height * 3);
    // ignore: avoid_print
    print('MEAN COLOUR ERROR preview vs export: ${meanError.toStringAsFixed(2)}');
    expect(meanError, lessThan(12));
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('a silent portrait phone video is read upright', () async {
    final turned = path('turned.mp4');
    await make(['-display_rotation', '90', '-i', wide, '-t', '2', '-an',
        '-c', 'copy', turned]);
    final info = await probeVideo(turned);
    expect((info.width, info.height, info.hasAudio), (1080, 1920, false));
    final size = fitSize(info.width, info.height, 640);
    final frame = await videoFrameAt(
      turned,
      Duration.zero,
      total: info.duration,
      width: size.width,
      height: size.height,
    );
    expect((frame.width, frame.height), (360, 640));
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('music is heard from where it is placed, clips can be silenced',
      () async {
    final studio = await open([wide, tall]);
    studio.trimClip(studio.project.clips[0].id, end: s(1));
    studio.changeClip(studio.project.clips[0].copyWith(speed: 0.25));
    await studio.addMusicPath(music, 'music.wav');
    studio.changeMusic(
      studio.project.music!.copyWith(at: s(2), volume: 1, fadeOut: 0),
    );
    final length = studio.project.outputLength;
    expect(length, s(8));

    final mix = path('mix.wav');
    expect(await mixAudio(studio.project, Duration.zero, length, mix), isTrue);
    final bytes = await File(mix).readAsBytes();
    final samples = bytes.buffer.asInt16List(bytes.length - (8 * 176400));
    int loudest(num from, num to) {
      var peak = 0;
      for (var i = (from * 88200).round(); i < (to * 88200).round(); i++) {
        if (samples[i].abs() > peak) peak = samples[i].abs();
      }
      return peak;
    }

    expect(loudest(0, 1.9), lessThan(50));
    expect(loudest(2.1, 7.9), greaterThan(1000));

    studio.changeMusic(studio.project.music!.copyWith(muted: true));
    studio.edit(
      (p) => p.copyWith(
        clips: [for (final c in p.clips) c.copyWith(muted: true)],
      ),
    );
    expect(await mixAudio(studio.project, Duration.zero, length, mix), isFalse);
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('sound splits off a clip onto the music track, and saves on its own',
      () async {
    final voiced = path('voiced.mp4');
    await make([
      '-f', 'lavfi', '-i', 'testsrc2=size=320x180:rate=24',
      '-f', 'lavfi', '-i', 'sine=frequency=440:sample_rate=44100',
      '-t', '6', '-c:v', await engine.encoder(), '-pix_fmt', 'yuv420p',
      '-c:a', 'aac', voiced,
    ]);
    // The first clip has no sound at all.
    final studio = await open([tall, voiced]);
    final id = studio.project.clips[1].id;
    studio.trimClip(id, start: s(1), end: s(5));
    studio.changeClip(studio.project.clip(id)!.copyWith(speed: 2));

    studio.select(ClipSelection(studio.project.clips[0].id));
    expect(studio.soundClip, isNull);
    studio.select(ClipSelection(id));
    studio.splitSound();

    final music = studio.project.music!;
    expect(music.path, voiced);
    expect((music.at, music.length, music.speed), (s(4), s(2), 2));
    expect((music.trimStart, music.trimEnd), (s(1), s(5)));
    expect(studio.project.clip(id)!.muted, isTrue);
    final kept = Project.fromJson(studio.project.toJson()).music!;
    expect((kept.speed, kept.length), (2, s(2)));

    // Heard from where the clip is, and only there.
    final mix = path('split.wav');
    final length = studio.project.outputLength;
    expect(length, s(6));
    expect(await mixAudio(studio.project, Duration.zero, length, mix), isTrue);
    final bytes = await File(mix).readAsBytes();
    final samples = bytes.buffer.asInt16List(bytes.length - (6 * 176400));
    int loudest(num from, num to) {
      var peak = 0;
      for (var i = (from * 88200).round(); i < (to * 88200).round(); i++) {
        if (samples[i].abs() > peak) peak = samples[i].abs();
      }
      return peak;
    }

    expect(loudest(0, 3.9), lessThan(50));
    expect(loudest(4.1, 5.8), greaterThan(1000));

    studio.undo();
    expect(studio.project.music, isNull);
    expect(studio.project.clip(id)!.muted, isFalse);
    studio.redo();
    expect(studio.project.music!.speed, 2);

    // As a file of its own, at the speed it plays.
    final wav = path('sound.wav');
    await extractSound(studio.project.clip(id)!, wav);
    for (final extension in ['mp3', 'm4a', 'wav']) {
      final out = path('saved sound.$extension');
      await encodeSound(wav, out);
      final heard = await probeAudio(out);
      expect(heard.inMilliseconds, closeTo(2000, 150), reason: extension);
    }

    // A video can also be picked as music, for its sound.
    await studio.addMusicPath(voiced, 'voiced.mp4');
    expect(studio.project.music!.length, greaterThan(s(5.8)));
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('cancelling stops the export', () async {
    final studio = await open([wide]);
    studio.addListener(() {
      if ((studio.progress ?? 0) > 0.1) studio.cancel();
    });
    await studio.render();
    expect(studio.rendered, isNull);
    expect(studio.message, 'Export cancelled.');
    expect(studio.rendering, isFalse);
  }, timeout: const Timeout(Duration(minutes: 2)));
}
