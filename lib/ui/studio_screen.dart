import 'dart:math';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/material.dart' hide Clip;
import 'package:flutter/services.dart';

import '../media/media.dart';
import '../studio_controller.dart';
import 'exploded_view.dart';
import 'iso.dart';
import 'motion.dart';
import 'panels.dart';
import 'saved_popup.dart';
import 'stage.dart';
import 'style_picker.dart';
import 'theme.dart';
import 'timeline.dart';

class StudioScreen extends StatefulWidget {
  const StudioScreen({super.key, this.openPath, this.controller});

  /// A file to open at launch ("Open with").
  final String? openPath;

  /// Supplied by tests; otherwise the screen makes its own.
  final StudioController? controller;

  @override
  State<StudioScreen> createState() => _StudioScreenState();
}

class _StudioScreenState extends State<StudioScreen> {
  late final studio = widget.controller ?? StudioController();
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // Closing the window skips dispose, so decoded add-ons are cleared here.
    _lifecycle = AppLifecycleListener(
      onExitRequested: () async {
        studio.library.close();
        return AppExitResponse.exit;
      },
    );
    final path = widget.openPath;
    if (path != null) studio.openPath(path);
    // A screen handed its own controller (tests) leaves the engine to it.
    if (widget.controller == null) studio.askEngine();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    studio.dispose();
    super.dispose();
  }

  /// Runs [action] straight away, or after asking if there is unsaved work.
  Future<void> _discarding(VoidCallback action) async {
    if (!studio.dirty || studio.project.isEmpty) return action();
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Tokens.surface,
        shape: const RoundedRectangleBorder(
          side: BorderSide(color: Tokens.lineStrong),
        ),
        title: Text(
          'DISCARD UNSAVED CHANGES?',
          style: labelStyle(size: 15, color: Tokens.text),
        ),
        content: const Text('This edit has changes that were not saved.'),
        actions: [
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.pop(context, false),
            child: const Text('KEEP EDITING'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('DISCARD'),
          ),
        ],
      ),
    );
    if (yes ?? false) action();
  }

  void _new() => _discarding(studio.newProject);

  void _open() => _discarding(studio.openProject);

  /// All shortcuts in one place, so that none of them steal keys from a text
  /// box.
  KeyEventResult _keys(FocusNode node, KeyEvent event) {
    final focused = FocusManager.instance.primaryFocus?.context;
    final typing =
        focused != null &&
        (focused.widget is EditableText ||
            focused.findAncestorWidgetOfExactType<EditableText>() != null);
    final keys = HardwareKeyboard.instance;
    final control = keys.isControlPressed || keys.isMetaPressed;
    final key = event.logicalKey;

    // The style picker covers the editor, so editing keys wait.
    if (studio.pickingStyle) {
      if (key != LogicalKeyboardKey.escape) return KeyEventResult.ignored;
      if (event is KeyDownEvent) studio.closeStylePicker();
      return KeyEventResult.handled;
    }

    if (studio.notice case final notice?
        when notice.kind != SavedKind.project) {
      if (key != LogicalKeyboardKey.escape) return KeyEventResult.ignored;
      if (event is KeyDownEvent) studio.dismissNotice();
      return KeyEventResult.handled;
    }

    final frame = keys.isShiftPressed
        ? const Duration(seconds: 1)
        : studio.frameTime;
    final VoidCallback? action = control
        ? switch (key) {
            LogicalKeyboardKey.keyS => studio.saveProject,
            LogicalKeyboardKey.keyO => _open,
            LogicalKeyboardKey.keyI => studio.addMedia,
            LogicalKeyboardKey.keyE ||
            LogicalKeyboardKey.enter => studio.export,
            LogicalKeyboardKey.keyZ when !typing =>
              keys.isShiftPressed ? studio.redo : studio.undo,
            LogicalKeyboardKey.keyY when !typing => studio.redo,
            LogicalKeyboardKey.keyD when !typing => studio.duplicateSelected,
            _ => null,
          }
        : typing
        ? null
        : switch (key) {
            LogicalKeyboardKey.space => studio.togglePlay,
            LogicalKeyboardKey.keyS => studio.split,
            LogicalKeyboardKey.delete ||
            LogicalKeyboardKey.backspace => studio.deleteSelected,
            LogicalKeyboardKey.arrowLeft => () => studio.seek(
              studio.position - frame,
            ),
            LogicalKeyboardKey.arrowRight => () => studio.seek(
              studio.position + frame,
            ),
            LogicalKeyboardKey.home => () => studio.seek(Duration.zero),
            LogicalKeyboardKey.escape => () {
              studio.rendering ? studio.cancel() : studio.select(null);
            },
            _ => null,
          };
    if (action == null) return KeyEventResult.ignored;
    final repeats =
        key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowRight;
    if (event is KeyDownEvent || (event is KeyRepeatEvent && repeats)) {
      action();
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    // A scope, so keys still arrive here after a text field lets go.
    return FocusScope(
      autofocus: true,
      onKeyEvent: _keys,
      child: ListenableBuilder(
        listenable: studio,
        builder: (context, _) => Scaffold(
          body: SafeArea(
            child: Stack(
              fit: StackFit.expand,
              children: [
                Column(
                  children: [
                    _TopBar(studio: studio, onNew: _new, onOpen: _open),
                    Expanded(
                      child: studio.hasMedia
                          ? Stack(
                              fit: StackFit.expand,
                              children: [
                                _editor(),
                                AnimatedSwitcher(
                                  duration: motionTime(context, 240),
                                  child: studio.pickingStyle
                                      ? StylePicker(studio: studio)
                                      : const SizedBox.shrink(),
                                ),
                              ],
                            )
                          : _Welcome(studio: studio, onOpen: _open),
                    ),
                    if (studio.hasMedia) _StatusBar(studio: studio),
                  ],
                ),
                SavedPopup(studio: studio),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _editor() {
    return LayoutBuilder(
      builder: (context, box) {
        if (box.maxWidth >= Tokens.wideBreakpoint) {
          return Column(
            children: [
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      width: Tokens.inspectorWidth,
                      child: ToolColumn(studio: studio),
                    ),
                    Expanded(child: Stage(studio: studio)),
                  ],
                ),
              ),
              Timeline(studio: studio),
            ],
          );
        }
        return Column(
          children: [
            Expanded(flex: 5, child: Stage(studio: studio)),
            Timeline(studio: studio),
            Expanded(
              flex: 4,
              child: ToolColumn(studio: studio, horizontal: true),
            ),
          ],
        );
      },
    );
  }
}

/// Name on the left; new, open, save and export on the right, with the export's
/// progress beside them.
class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.studio,
    required this.onNew,
    required this.onOpen,
  });

  final StudioController studio;
  final VoidCallback onNew;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final idle = !studio.rendering;
    return Container(
      height: 54,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: Tokens.line)),
      ),
      child: LayoutBuilder(
        builder: (context, box) {
          final roomy = box.maxWidth >= 760;
          final spare = box.maxWidth >= 1200;
          final actions = Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (studio.rendering) ...[
                AsciiBar(studio.progress ?? 0, width: roomy ? 18 : 6),
                const SizedBox(width: 10),
                AsciiButton(
                  'CANCEL',
                  hint: 'Esc',
                  height: 34,
                  onPressed: studio.cancel,
                ),
                const SizedBox(width: 8),
              ] else if (spare && studio.saved?.path != null) ...[
                AsciiButton(
                  'OPEN FILE',
                  height: 34,
                  onPressed: studio.openFile,
                ),
                const SizedBox(width: 6),
                AsciiButton(
                  'IN FOLDER',
                  height: 34,
                  onPressed: studio.showInFolder,
                ),
                const SizedBox(width: 20),
              ],
              if (studio.hasMedia) ...[
                if (idle) ...[
                  AsciiButton(
                    'UNDO',
                    glyph: '<-',
                    height: 34,
                    hint: 'Undo (Ctrl+Z)',
                    onPressed: studio.canUndo && !studio.pickingStyle
                        ? studio.undo
                        : null,
                  ),
                  const SizedBox(width: 6),
                  AsciiButton(
                    'REDO',
                    glyph: '->',
                    height: 34,
                    hint: 'Redo (Ctrl+Y)',
                    onPressed: studio.canRedo && !studio.pickingStyle
                        ? studio.redo
                        : null,
                  ),
                  const SizedBox(
                    height: 20,
                    child: VerticalDivider(width: 20),
                  ),
                ],
                AsciiButton('NEW', height: 34, onPressed: idle ? onNew : null),
                const SizedBox(width: 6),
                AsciiButton(
                  'OPEN',
                  height: 34,
                  hint: 'Open project (Ctrl+O)',
                  onPressed: idle && videoSupported ? onOpen : null,
                ),
                const SizedBox(width: 6),
                AsciiButton(
                  'SAVE',
                  height: 34,
                  hint: 'Save project (Ctrl+S)',
                  onPressed: idle && videoSupported ? studio.saveProject : null,
                ),
                const SizedBox(width: 10),
                AsciiButton(
                  !videoSupported
                      ? 'EXPORT PNG'
                      : studio.rendered != null && studio.saved == null
                      ? 'SAVE MP4'
                      : 'EXPORT',
                  glyph: '>>',
                  primary: true,
                  height: 34,
                  hint: 'Ctrl+E',
                  onPressed: idle ? studio.export : null,
                ),
              ],
            ],
          );
          return Row(
            children: [
              const CubeMark(),
              const SizedBox(width: 12),
              if (roomy) ...[
                ScrambleText(
                  'ASCII STUDIO',
                  style: labelStyle(size: 15, color: Tokens.text, spacing: 3.5),
                ),
                if (studio.hasMedia)
                  const SizedBox(
                    height: 20,
                    child: VerticalDivider(width: 28),
                  ),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, rest) => Row(
                      children: [
                        Expanded(
                          child: Text(
                            studio.hasMedia
                                ? '${studio.projectName}'
                                      '${studio.dirty ? ' *' : ''}'
                                : '',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: monoStyle(size: 12),
                          ),
                        ),
                        // Shrinks rather than runs off when space is tight.
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: max(0, rest.maxWidth - 60),
                          ),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: actions,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ] else
                // Narrow windows shrink the buttons rather than lose any.
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: actions,
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// The facts of what will be written, like a drawing's title block.
class _StatusBar extends StatelessWidget {
  const _StatusBar({required this.studio});

  final StudioController studio;

  @override
  Widget build(BuildContext context) {
    final project = studio.project;
    final size = project.frameSize;
    final message = studio.message;
    return Container(
      height: 28,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: Tokens.line)),
      ),
      child: LayoutBuilder(
        builder: (context, box) => Row(
          children: [
            Flexible(
              child: Text(
                '${size.width}×${size.height} · ${project.fps} FPS · '
                '${project.frameCount} FRAMES',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: monoStyle(),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: message == null
                  ? const SizedBox()
                  : Semantics(
                      liveRegion: true,
                      label: message,
                      excludeSemantics: true,
                      child: _Typed(message),
                    ),
            ),
            if (box.maxWidth > 700) ...[
              const SizedBox(width: 16),
              Text(studio.engine, style: monoStyle()),
            ],
          ],
        ),
      ),
    );
  }
}

/// A message that types itself out behind a cursor.
class _Typed extends StatelessWidget {
  const _Typed(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<int>(
    key: ValueKey(text),
    tween: IntTween(begin: 0, end: text.length),
    duration: motionTime(context, (text.length * 14).clamp(120, 700)),
    builder: (context, shown, _) => Text(
      '> ${text.substring(0, shown)}${shown < text.length ? '_' : ''}',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: monoStyle(color: Tokens.text),
    ),
  );
}

class _Welcome extends StatelessWidget {
  const _Welcome({required this.studio, required this.onOpen});

  final StudioController studio;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final message = studio.message;
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        children: [
          const Expanded(child: ExplodedView()),
          const SizedBox(height: 16),
          Semantics(
            header: true,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: ScrambleText(
                'ADD FOOTAGE, PICK A STYLE',
                style: labelStyle(size: 26, color: Tokens.text, spacing: 5),
              ),
            ),
          ),
          const SizedBox(height: 16),
          if (studio.loading > 0)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const AsciiSpinner(),
                const SizedBox(width: 10),
                Text('READING FILE', style: labelStyle()),
              ],
            )
          else ...[
            Wrap(
              spacing: 12,
              runSpacing: 12,
              alignment: WrapAlignment.center,
              children: [
                AsciiButton(
                  videoSupported ? 'ADD VIDEOS / PICTURES' : 'ADD PICTURES',
                  glyph: '+',
                  primary: true,
                  onPressed: studio.addMedia,
                ),
                AsciiButton(
                  'BLANK CARD',
                  glyph: '[ ]',
                  onPressed: studio.addBlank,
                ),
                if (videoSupported)
                  AsciiButton('OPEN PROJECT', glyph: '>_', onPressed: onOpen),
                if (studio.canUndo)
                  AsciiButton('UNDO', glyph: '<-', onPressed: studio.undo),
              ],
            ),
            const SizedBox(height: 12),
            Text('CTRL+I  ADD     CTRL+O  PROJECT', style: monoStyle()),
          ],
          if (message != null) ...[
            const SizedBox(height: 12),
            Semantics(
              liveRegion: true,
              child: Text(message, textAlign: TextAlign.center),
            ),
          ],
        ],
      ),
    );
  }
}
