import 'dart:async';
import 'dart:io';

import 'package:ascii_studio/media/media.dart';
import 'package:ascii_studio/project/project.dart';
import 'package:ascii_studio/studio_controller.dart';
import 'package:ascii_studio/ui/saved_popup.dart';
import 'package:ascii_studio/ui/studio_screen.dart';
import 'package:ascii_studio/ui/theme.dart';
// Part of file_picker, faked here so no real dialog opens.
// ignore: depend_on_referenced_packages
import 'package:file_picker_platform_interface/file_picker_platform_interface.dart';
import 'package:flutter/material.dart' hide Clip;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Stands in for the system's save dialog.
class _Dialog extends FilePickerPlatform {
  _Dialog(this.answer);

  /// The path the person picks, or null if they cancel.
  String? answer;

  @override
  Future<Uri?> saveFile({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
    String? dialogTitle,
    String? initialDirectory,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileSaving,
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async => answer == null ? null : Uri.file(answer!);
}

/// Drives the editor with pointer and keys. Uses blank cards, so it needs no
/// media files.
void main() {
  late StudioController studio;
  // The tests keep their add-ons away from the person's own.
  late Directory library;
  setUpAll(
    () async => library = await Directory.systemTemp.createTemp('ascii_ui_'),
  );
  tearDownAll(() => library.delete(recursive: true));

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 120)),
      );
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  Future<void> open(
    WidgetTester tester, {
    int cards = 2,
    bool pickStyle = true,
  }) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(1440, 870);
    addTearDown(tester.view.reset);
    studio = StudioController(library: AddonLibrary(root: library.path));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: StudioScreen(controller: studio),
      ),
    );
    for (var i = 0; i < cards; i++) {
      studio.addBlank();
    }
    // The first footage asks for a style, over the editor.
    if (pickStyle) studio.chooseStyle(VideoStyle.ascii);
    await settle(tester);
  }

  Future<void> press(
    WidgetTester tester,
    LogicalKeyboardKey key, {
    bool control = false,
  }) async {
    if (control) {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    }
    await tester.sendKeyEvent(key);
    if (control) await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await settle(tester);
  }

  testWidgets('new footage asks for a style, which can be changed later', (
    tester,
  ) async {
    await open(tester, pickStyle: false);
    expect(studio.pickingStyle, isTrue);
    expect(find.text('PICK A STYLE'), findsOneWidget);
    expect(find.textContaining('SOON'), findsNWidgets(2));

    // Editing keys wait while the picker is up.
    await press(tester, LogicalKeyboardKey.delete);
    expect(studio.project.clips, hasLength(2));

    // A style still to come cannot be chosen.
    await tester.tap(find.text('TOY BLOCKS'), warnIfMissed: false);
    await settle(tester);
    expect(studio.pickingStyle, isTrue);

    await tester.tap(find.text('COMIC POP'));
    await settle(tester);
    expect(studio.project.style, VideoStyle.comic);
    expect(find.text('PICK A STYLE'), findsNothing);
    await tester.tap(find.text('STYLE'));
    await settle(tester);
    expect(find.text('PRINT DOTS'), findsOneWidget);

    await tester.tap(find.text('COMIC POP  ·  CHANGE'));
    await settle(tester);
    await press(tester, LogicalKeyboardKey.escape);
    expect(studio.pickingStyle, isFalse);
    expect(studio.project.style, VideoStyle.comic);
  });

  testWidgets('split, delete and undo from the keyboard', (tester) async {
    await open(tester, cards: 1);
    studio.seek(const Duration(seconds: 1));
    await press(tester, LogicalKeyboardKey.keyS);
    expect(studio.project.clips, hasLength(2));
    await press(tester, LogicalKeyboardKey.delete);
    expect(studio.project.clips, hasLength(1));
    await press(tester, LogicalKeyboardKey.keyZ, control: true);
    expect(studio.project.clips, hasLength(2));
    await press(tester, LogicalKeyboardKey.keyY, control: true);
    expect(studio.project.clips, hasLength(1));
  });

  testWidgets('the undo and redo buttons step back and forward', (tester) async {
    await open(tester, cards: 1);
    studio.seek(const Duration(seconds: 1));
    await press(tester, LogicalKeyboardKey.keyS);
    expect(studio.project.clips, hasLength(2));

    await tester.tap(find.text('UNDO'));
    await settle(tester);
    expect(studio.project.clips, hasLength(1));
    await tester.tap(find.text('REDO'));
    await settle(tester);
    expect(studio.project.clips, hasLength(2));

    studio.chooseStyle(VideoStyle.retro);
    await settle(tester);
    await tester.tap(find.text('STYLE'));
    await settle(tester);
    expect(find.text('CHUNKY PIXELS'), findsOneWidget);
    await tester.tap(find.text('UNDO'));
    await settle(tester);
    expect(studio.project.style, VideoStyle.ascii);
  });

  testWidgets('the neon controls fit a narrow window and work', (tester) async {
    await open(tester, cards: 1);
    studio.chooseStyle(VideoStyle.cyberpunk);
    await settle(tester);
    await tester.tap(find.text('STYLE'));
    await settle(tester);
    for (final width in [1440.0, 1024.0, 760.0]) {
      tester.view.physicalSize = Size(width, 870);
      await settle(tester);
      expect(tester.takeException(), isNull, reason: '$width wide');
    }
    tester.view.physicalSize = const Size(1440, 870);
    await settle(tester);

    await tester.tap(find.text('ACID'));
    await settle(tester);
    expect(studio.project.cyber.look.label, 'ACID');
    await tester.ensureVisible(find.text('NEGATIVE'));
    await settle(tester);
    await tester.tap(
      find.descendant(
        of: find
            .ancestor(of: find.text('NEGATIVE'), matching: find.byType(Row))
            .first,
        matching: find.byType(Switch),
      ),
    );
    await settle(tester);
    expect(studio.project.cyber.negative, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('nothing in the top bar runs off a smaller window', (
    tester,
  ) async {
    await open(tester);
    for (final width in [1440.0, 1200.0, 1024.0, 900.0, 760.0, 700.0]) {
      tester.view.physicalSize = Size(width, 870);
      await settle(tester);
      expect(tester.takeException(), isNull, reason: '$width wide');
      for (final label in ['UNDO', 'REDO', 'NEW', 'SAVE', 'EXPORT']) {
        final button = find.text(label);
        expect(button, findsWidgets, reason: '$label at $width');
        expect(
          tester.getRect(button.first).right,
          lessThanOrEqualTo(width),
          reason: '$label at $width',
        );
      }
    }
  });

  testWidgets('a save is announced by a card that Escape closes', (
    tester,
  ) async {
    final dialog = _Dialog('${library.path}${Platform.pathSeparator}shot.png');
    final real = FilePickerPlatform.instance;
    FilePickerPlatform.instance = dialog;
    addTearDown(() => FilePickerPlatform.instance = real);
    await open(tester);

    Future<void> savePicture() async {
      unawaited(studio.exportFrame());
      for (var i = 0; i < 60 && studio.notice == null; i++) {
        await settle(tester);
      }
      await settle(tester);
    }

    await savePicture();
    expect(find.text('shot.png'), findsOneWidget);
    Finder onCard(String label) => find.descendant(
      of: find.byType(SavedPopup),
      matching: find.text(label),
    );
    expect(onCard('PICTURE SAVED'), findsOneWidget);
    expect(onCard('OPEN'), findsOneWidget);
    expect(onCard('PLAY'), findsNothing);
    expect(find.text('SHOW IN FOLDER'), findsOneWidget);
    // Editing keys wait while it is up.
    await press(tester, LogicalKeyboardKey.delete);
    expect(studio.project.clips, hasLength(2));
    await press(tester, LogicalKeyboardKey.escape);
    expect(studio.notice, isNull);
    expect(find.text('SHOW IN FOLDER'), findsNothing);

    await savePicture();
    await tester.tap(find.text('DONE'));
    await settle(tester);
    expect(studio.notice, isNull);

    // A click beside the card closes it too.
    await savePicture();
    await tester.tapAt(const Offset(40, 400));
    await settle(tester);
    expect(studio.notice, isNull);

    // Nothing chosen in the dialog, nothing announced.
    dialog.answer = null;
    await tester.runAsync(studio.exportFrame);
    await settle(tester);
    expect(studio.notice, isNull);
  });

  testWidgets('saving the project shows a note that leaves by itself', (
    tester,
  ) async {
    final real = FilePickerPlatform.instance;
    FilePickerPlatform.instance = _Dialog(
      '${library.path}${Platform.pathSeparator}mine.asciiproj',
    );
    addTearDown(() => FilePickerPlatform.instance = real);
    await open(tester);
    await tester.runAsync(studio.saveProject);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('PROJECT SAVED'), findsOneWidget);
    // It does not take the keyboard.
    studio.seek(const Duration(seconds: 1));
    await press(tester, LogicalKeyboardKey.keyS);
    expect(studio.project.clips, hasLength(3));
    await tester.pump(const Duration(seconds: 3));
    await settle(tester);
    expect(find.text('PROJECT SAVED'), findsNothing);
  });

  testWidgets('typing in the text box never triggers shortcuts', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.text('TEXT'));
    await settle(tester);
    await tester.enterText(find.byType(TextField), 'sassy');
    await press(tester, LogicalKeyboardKey.keyS);
    await press(tester, LogicalKeyboardKey.backspace);
    await press(tester, LogicalKeyboardKey.space);
    expect(studio.project.clips, hasLength(2));
    expect(studio.playing, isFalse);

    await tester.tap(find.text('ADD TEXT'));
    await settle(tester);
    final added = studio.project.layers.single as TextLayer;
    expect(added.look, TextLook.banner);
    expect(added.motion, TextMotion.type);
  });

  testWidgets('an add-on is added from its card and dragged into place', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.text('ADD-ONS'));
    await settle(tester);
    expect(find.text('UPLOAD ADD-ON'), findsOneWidget);
    await tester.tap(find.text('BUILT-IN DRAWINGS'));
    await settle(tester);
    await tester.tap(find.text('STAR TWINKLE'));
    await settle(tester);
    final added = studio.project.layers.single as AddonLayer;
    expect(added.kind, AddonKind.star);
    expect((added.x, added.y), (0.5, 0.5));

    // Drawing the preview takes many round trips to the graphics engine.
    for (var i = 0; i < 80 && studio.preview == null; i++) {
      await settle(tester);
    }
    final handle = find.byWidgetPredicate(
      (w) => w is Semantics && w.properties.label == 'Move STAR TWINKLE',
    );
    await tester.drag(
      handle,
      const Offset(150, -80),
    );
    await settle(tester);
    final moved = studio.project.layers.single;
    expect(moved.x, greaterThan(0.55));
    expect(moved.y, lessThan(0.45));
    // The whole drag is one undo step.
    studio.undo();
    expect(studio.project.layers.single.x, 0.5);
  });

  testWidgets('clips are reordered and trimmed on the timeline', (
    tester,
  ) async {
    await open(tester);
    final ids = [for (final c in studio.project.clips) c.id];
    final first = find.bySemanticsLabel(RegExp('^Clip Blank')).first;
    final width = tester.getSize(first).width;

    await tester.drag(first, Offset(width * 1.2, 0));
    await settle(tester);
    expect(studio.project.clips.map((c) => c.id), ids.reversed);

    studio.select(ClipSelection(ids.first));
    await settle(tester);
    await tester.drag(
      find.bySemanticsLabel(RegExp('Trim the end')),
      Offset(-width / 2, 0),
    );
    await settle(tester);
    expect(
      studio.project.clip(ids.first)!.length,
      lessThan(const Duration(milliseconds: 2400)),
    );
  });

  testWidgets('leaving unsaved work asks first', (tester) async {
    await open(tester);
    await tester.tap(find.text('NEW'));
    await settle(tester);
    expect(find.text('DISCARD UNSAVED CHANGES?'), findsOneWidget);
    await tester.tap(find.text('KEEP EDITING'));
    await settle(tester);
    expect(studio.project.clips, hasLength(2));

    await tester.tap(find.text('NEW'));
    await settle(tester);
    await tester.tap(find.text('DISCARD'));
    await settle(tester);
    expect(studio.project.clips, isEmpty);
    expect(find.text('BLANK CARD'), findsOneWidget);
  });
}
