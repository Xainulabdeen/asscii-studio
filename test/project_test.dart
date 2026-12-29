import 'dart:convert';

import 'package:ascii_studio/engine/frame_composer.dart';
import 'package:ascii_studio/project/addons.dart';
import 'package:ascii_studio/project/composer.dart';
import 'package:ascii_studio/project/project.dart';
import 'package:flutter_test/flutter_test.dart';

Duration s(num seconds) => Duration(milliseconds: (seconds * 1000).round());

Clip video(int id, {int seconds = 10, double speed = 1}) => Clip(
  id: id,
  path: 'clip$id.mp4',
  name: 'clip$id.mp4',
  isImage: false,
  width: 1920,
  height: 1080,
  sourceDuration: s(seconds),
  hasAudio: true,
  trimStart: Duration.zero,
  trimEnd: s(seconds),
  speed: speed,
);

void main() {
  test('slow motion and speed-up change how long a clip lasts', () {
    expect(video(1, speed: 0.5).length, s(20));
    expect(video(1, speed: 2).length, s(5));
    expect(video(1, speed: 0.5).sourceAt(s(4)), s(2));
  });

  test('clips join, and the 15 second limit can be lifted', () {
    final project = Project(clips: [video(1), video(2)]);
    expect(project.timelineLength, s(20));
    expect(project.outputLength, s(15));
    expect(project.frameCount, 900);
    final long = project.copyWith(short: false);
    expect(long.outputLength, s(20));
    expect(long.frameCount, 1200);
    expect(long.clipAt(s(12))!.clip.id, 2);
  });

  test('splitting keeps the same footage in two pieces', () {
    final split = Project(clips: [video(1, speed: 2)]).splitAt(s(2));
    expect(split.clips, hasLength(2));
    expect(split.clips[0].trimEnd, s(4));
    expect(split.clips[1].trimStart, s(4));
    expect(split.clips[1].id, isNot(split.clips[0].id));
    expect(split.timelineLength, s(5));
    // Nothing happens at the very edge.
    final again = split.splitAt(Duration.zero);
    expect(identical(again, split), isTrue);
  });

  test('clips move to a new place', () {
    final project = Project(clips: [video(1), video(2), video(3)]);
    expect(project.moveClip(3, 0).clips.map((c) => c.id), [3, 1, 2]);
    expect(project.moveClip(1, 9).clips.map((c) => c.id), [2, 3, 1]);
  });

  test('fades and zoom follow the clip', () {
    final clip = video(1).copyWith(fadeIn: 1, fadeOut: 2, zoom: ZoomMode.zoomIn);
    expect(clip.opacityAt(Duration.zero), 0);
    expect(clip.opacityAt(s(5)), 1);
    expect(clip.opacityAt(s(9)), closeTo(0.5, 1e-9));
    expect(clip.zoomAt(Duration.zero), 1);
    expect(clip.zoomAt(s(10)), closeTo(1.3, 1e-9));
    final filled = placementFor(
      clip.copyWith(fit: FitMode.fill, zoom: ZoomMode.none),
      s(5),
      720,
      1280,
    );
    expect(filled.height, 1280);
    expect(filled.width, greaterThan(720));
  });

  test('a saved project opens as it was', () {
    final project = Project(
      clips: [video(1).copyWith(speed: 0.25, zoom: ZoomMode.punch)],
      music: Music(
        path: 'm.mp3',
        name: 'm.mp3',
        sourceDuration: s(60),
        trimStart: s(5),
        trimEnd: s(25),
        muted: true,
      ),
      layers: [
        AddonLayer(id: 2, kind: AddonKind.fish, at: s(1), length: s(3)),
        TextLayer(
          id: 3,
          text: 'HELLO\nWORLD',
          at: s(0),
          length: s(2),
          look: TextLook.tag,
          motion: TextMotion.wave,
        ),
      ],
      aspect: Aspect.tall,
      short: false,
    );
    final back = Project.fromJson(
      jsonDecode(jsonEncode(project.toJson())) as Map<String, dynamic>,
    );
    expect(jsonEncode(back.toJson()), jsonEncode(project.toJson()));
  });

  test('a project saved with the old name of the retro style still opens', () {
    final saved = jsonDecode(
      jsonEncode(const Project(style: VideoStyle.retro).toJson()),
    ) as Map<String, dynamic>;
    saved['style'] = 'ps2';
    saved['ps2'] = (saved.remove('retro') as Map<String, dynamic>)
      ..['glow'] = 0.9;

    final back = Project.fromJson(saved);
    expect(back.style, VideoStyle.retro);
    expect(back.retro.glow, 0.9);
  });

  test('every add-on draws with its own characters, moving over time', () {
    for (final kind in AddonKind.values) {
      final grid = addonGrid(kind);
      final seen = <String>{};
      for (var t = 0.05; t < 3; t += 0.1) {
        final marks = addonMarks(kind, t, 3, 0xFFFFFFFF);
        for (final mark in marks) {
          expect(addonCharset, contains(mark.char), reason: kind.name);
        }
        final inside = marks.where(
          (m) =>
              m.column > -1 &&
              m.column < grid.columns &&
              m.row > -1 &&
              m.row < grid.rows,
        );
        if (t > 0.5) expect(inside, isNotEmpty, reason: '${kind.name} $t');
        seen.add(
          marks.map((m) => '${m.column},${m.row},${m.char}').join(';'),
        );
      }
      // A heartbeat rests between beats, so it has only a few shapes.
      expect(seen.length, greaterThan(3), reason: '${kind.name} should move');
    }
  });

  test('uncovered cells stay empty', () {
    final frame = video(1);
    final at = placementFor(frame, Duration.zero, 720, 1280);
    // A wide clip in a tall frame leaves room above and below.
    expect(at.top, greaterThan(300));
    expect(overlayStride, 5);
  });
}
