import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart' hide Clip;

import '../project/project.dart';
import '../studio_controller.dart';
import 'motion.dart';
import 'theme.dart';

const _gutter = 14.0;
const _rulerHeight = 20.0;
const _laneHeight = 22.0;
const _clipHeight = 54.0;
const _musicHeight = 24.0;

/// Transport buttons over the tracks: layers, clips and music against time.
class Timeline extends StatefulWidget {
  const Timeline({super.key, required this.studio});

  final StudioController studio;

  @override
  State<Timeline> createState() => _TimelineState();
}

class _TimelineState extends State<Timeline> {
  final scroll = ScrollController();

  /// 1 fits the whole edit in the window.
  double zoom = 1;

  /// Pixels per second, held still while something is being dragged so the
  /// tracks do not rescale under the pointer.
  double? held;
  double pixels = 40;

  /// The clip being dragged to a new place, and how far.
  int? moving;
  double movedBy = 0;

  /// Where a drag began, in timeline or source time.
  Duration origin = Duration.zero;
  double dragged = 0;
  int drags = 0;

  StudioController get studio => widget.studio;

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  double x(Duration time) => _gutter + time.inMicroseconds / 1e6 * pixels;

  Duration timeAt(double dx) => Duration(
    microseconds: (max(0, dx - _gutter) / pixels * 1e6).round(),
  );

  void startDrag(Duration from) {
    held = pixels;
    origin = from;
    dragged = 0;
    drags++;
  }

  /// The dragged distance as time.
  Duration delta(double dx) {
    dragged += dx;
    return Duration(microseconds: (dragged / pixels * 1e6).round());
  }

  void endDrag() => setState(() => held = null);

  void follow() {
    if (!studio.playing || !scroll.hasClients) return;
    final at = x(studio.position);
    final view = scroll.position.viewportDimension;
    if (at > scroll.offset + view - 40 || at < scroll.offset) {
      scroll.jumpTo(
        (at - view * 0.2).clamp(0.0, scroll.position.maxScrollExtent),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) follow();
    });
    final layers = studio.project.layers;
    final lanes = _lanes(layers);
    final layerHeight = _laneHeight * lanes.length.clamp(2, 3);
    final height =
        _rulerHeight + layerHeight + _clipHeight + _musicHeight + 14;

    return DecoratedBox(
      decoration: const BoxDecoration(
        color: Tokens.canvas,
        border: Border(top: BorderSide(color: Tokens.line)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _Transport(
            studio: studio,
            onZoom: (factor) =>
                setState(() => zoom = (zoom * factor).clamp(1.0, 40.0)),
          ),
          SizedBox(
            height: height,
            child: IgnorePointer(
              ignoring: studio.rendering,
              child: LayoutBuilder(
                builder: (context, box) => _tracks(box.maxWidth, lanes,
                    layerHeight),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Layers packed into rows so that none overlap.
  List<List<Layer>> _lanes(List<Layer> layers) {
    final lanes = <List<Layer>>[];
    for (final layer in [...layers]..sort((a, b) => a.at.compareTo(b.at))) {
      final free = lanes.where((l) => l.last.end <= layer.at).firstOrNull;
      free == null ? lanes.add([layer]) : free.add(layer);
    }
    return lanes;
  }

  Widget _tracks(
    double width,
    List<List<Layer>> lanes,
    double layerHeight,
  ) {
    final project = studio.project;
    final total = max(1.0, project.timelineLength.inMicroseconds / 1e6);
    pixels = held ?? max(2.0, (width - _gutter * 2) / total * zoom);
    final content = max(width, total * pixels + _gutter * 2);
    final limit = project.timelineLength > project.outputLength
        ? x(project.outputLength)
        : null;

    return Scrollbar(
      controller: scroll,
      child: SingleChildScrollView(
        controller: scroll,
        scrollDirection: Axis.horizontal,
        child: SizedBox(
          width: content,
          child: Stack(
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _ruler(),
                  SizedBox(
                    height: layerHeight,
                    child: SingleChildScrollView(
                      child: Column(
                        children: [
                          for (final lane in lanes) _layerLane(lane),
                          if (lanes.isEmpty)
                            _emptyLane('ADD-ONS AND TEXT APPEAR HERE'),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  _clipLane(),
                  const SizedBox(height: 4),
                  _musicLane(),
                ],
              ),
              if (limit != null)
                Positioned(
                  left: limit,
                  right: 0,
                  top: 0,
                  bottom: 0,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: const BoxDecoration(
                        color: Color(0xB3000000),
                        border: Border(left: BorderSide(color: Tokens.text)),
                      ),
                      child: Align(
                        alignment: Alignment.topLeft,
                        child: Padding(
                          padding: const EdgeInsets.all(4),
                          child: Text(
                            '15 SEC LIMIT',
                            maxLines: 1,
                            softWrap: false,
                            style: labelStyle(size: 9),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              Positioned(
                left: x(studio.position) - 5,
                top: 0,
                bottom: 0,
                width: 11,
                child: const IgnorePointer(
                  child: CustomPaint(painter: _PlayheadPainter()),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _ruler() => Semantics(
    label: 'Timeline position ${formatTime(studio.position)}',
    slider: true,
    child: MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (d) => studio.seek(timeAt(d.localPosition.dx)),
        onHorizontalDragUpdate: (d) => studio.seek(timeAt(d.localPosition.dx)),
        child: SizedBox(
          height: _rulerHeight,
          child: CustomPaint(painter: _RulerPainter(pixels)),
        ),
      ),
    ),
  );

  Widget _emptyLane(String text) => SizedBox(
    height: _laneHeight,
    child: Align(
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.only(left: _gutter),
        child: Text(text, style: labelStyle(size: 9, color: Tokens.lineStrong)),
      ),
    ),
  );

  Widget _layerLane(List<Layer> lane) => SizedBox(
    height: _laneHeight,
    child: Stack(
      children: [
        for (final layer in lane)
          Positioned(
            key: ValueKey(layer.id),
            left: x(layer.at),
            width: max(14, layer.length.inMicroseconds / 1e6 * pixels),
            top: 1,
            bottom: 1,
            child: _layerBlock(layer),
          ),
      ],
    ),
  );

  Widget _layerBlock(Layer layer) {
    final chosen = studio.selectedLayer?.id == layer.id;
    final glyph = switch (layer) {
      TextLayer() => 'Aa',
      AddonLayer() => '<3',
      MediaLayer() => '[>]',
    };
    return PopIn(
      child: Stack(
        children: [
          Positioned.fill(
            child: MouseRegion(
              cursor: SystemMouseCursors.grab,
              child: GestureDetector(
                onTap: () {
                  studio.select(LayerSelection(layer.id));
                  if (!layer.isShownAt(studio.position)) {
                    studio.seek(layer.at + layer.length * 0.5);
                  }
                },
                onHorizontalDragStart: (_) {
                  startDrag(layer.at);
                  studio.select(LayerSelection(layer.id));
                },
                onHorizontalDragUpdate: (d) {
                  var at = origin + delta(d.delta.dx);
                  if (at < Duration.zero) at = Duration.zero;
                  studio.changeLayer(layer.change(at: at), merge: 'drag$drags');
                },
                onHorizontalDragEnd: (_) => endDrag(),
                child: Container(
                  padding: const EdgeInsets.only(left: 5),
                  alignment: Alignment.centerLeft,
                  decoration: BoxDecoration(
                    color: chosen ? Tokens.text : Tokens.raised,
                    border: Border.all(
                      color: chosen ? Tokens.text : Tokens.lineStrong,
                    ),
                  ),
                  child: Text(
                    '$glyph ${layer.title}',
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.clip,
                    style: monoStyle(
                      size: 10,
                      color: chosen ? Tokens.canvas : Tokens.text,
                    ),
                  ),
                ),
              ),
            ),
          ),
          _edge(
            right: true,
            label: 'Change how long it lasts',
            onStart: () => startDrag(layer.length),
            onUpdate: (dx) {
              var length = origin + delta(dx);
              if (length < const Duration(milliseconds: 300)) {
                length = const Duration(milliseconds: 300);
              }
              studio.changeLayer(
                layer.change(length: length),
                merge: 'drag$drags',
              );
            },
          ),
        ],
      ),
    );
  }

  /// A grip on the side of a block.
  Widget _edge({
    required bool right,
    required String label,
    required VoidCallback onStart,
    required ValueChanged<double> onUpdate,
    bool visible = false,
  }) => Positioned(
    top: 0,
    bottom: 0,
    left: right ? null : 0,
    right: right ? 0 : null,
    width: 9,
    child: Semantics(
      label: label,
      child: MouseRegion(
        cursor: SystemMouseCursors.resizeLeftRight,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: (_) => onStart(),
          onHorizontalDragUpdate: (d) => onUpdate(d.delta.dx),
          onHorizontalDragEnd: (_) => endDrag(),
          child: visible
              ? ColoredBox(
                  color: Tokens.text,
                  child: Center(
                    child: Text(
                      '|',
                      style: monoStyle(size: 14, color: Tokens.canvas),
                    ),
                  ),
                )
              : null,
        ),
      ),
    ),
  );

  Widget _clipLane() {
    final placed = studio.project.placed.toList();
    return SizedBox(
      height: _clipHeight,
      child: Stack(
        clipBehavior: ui.Clip.none,
        children: [
          // The one being moved is drawn last, above the others.
          for (final entry in [
            ...placed.where((p) => p.clip.id != moving),
            ...placed.where((p) => p.clip.id == moving),
          ])
            AnimatedPositioned(
              key: ValueKey(entry.clip.id),
              // Neighbours slide into place on a spring.
              duration: held != null || moving != null
                  ? Duration.zero
                  : motionTime(context),
              curve: const SpringCurve(),
              left: x(entry.at) + (moving == entry.clip.id ? movedBy : 0),
              width: max(6, entry.clip.length.inMicroseconds / 1e6 * pixels),
              top: 0,
              bottom: 0,
              child: _clipBlock(entry, placed),
            ),
        ],
      ),
    );
  }

  Widget _clipBlock(Placed entry, List<Placed> all) {
    final clip = entry.clip;
    final chosen = studio.selectedClip?.id == clip.id;
    final tags = [
      if (clip.speed != 1) '${clip.speed}×',
      if (clip.zoom != ZoomMode.none) 'ZOOM',
      if (clip.fadeIn > 0 || clip.fadeOut > 0) 'FADE',
      if (clip.muted) 'MUTE',
    ].join(' ');

    return PopIn(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 1),
        child: Stack(
          children: [
            Positioned.fill(
              child: Semantics(
                button: true,
                selected: chosen,
                label: 'Clip ${clip.name}',
                child: MouseRegion(
                  cursor: SystemMouseCursors.grab,
                  child: GestureDetector(
                    onTapUp: (d) {
                      studio.select(ClipSelection(clip.id));
                      studio.seek(
                        entry.at + timeAt(d.localPosition.dx + _gutter),
                      );
                    },
                    onHorizontalDragStart: (_) {
                      studio.select(ClipSelection(clip.id));
                      setState(() {
                        moving = clip.id;
                        movedBy = 0;
                      });
                    },
                    onHorizontalDragUpdate: (d) =>
                        setState(() => movedBy += d.delta.dx),
                    onHorizontalDragEnd: (_) => drop(entry, all),
                    onHorizontalDragCancel: () =>
                        setState(() => moving = null),
                    child: DecoratedBox(
                      position: DecorationPosition.foreground,
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: chosen ? Tokens.text : Tokens.lineStrong,
                          width: chosen ? 2 : 1,
                        ),
                      ),
                      child: CustomPaint(
                        painter: _StripPainter(
                          clip,
                          studio.thumbnails[clip.path] ?? const [],
                        ),
                        child: Align(
                          alignment: Alignment.bottomLeft,
                          child: Container(
                            color: const Color(0xC0000000),
                            margin: const EdgeInsets.fromLTRB(10, 0, 0, 3),
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: Text(
                              '${(entry.index + 1).toString().padLeft(2, '0')} '
                              '${formatTime(clip.length)}'
                              '${tags.isEmpty ? '' : '  $tags'}',
                              maxLines: 1,
                              softWrap: false,
                              overflow: TextOverflow.clip,
                              style: monoStyle(size: 10, color: Tokens.text),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (chosen) ...[
              _edge(
                right: false,
                visible: true,
                label: 'Trim the start',
                onStart: () => startDrag(clip.trimStart),
                onUpdate: (dx) => studio.trimClip(
                  clip.id,
                  // Pictures have no inner start; their end moves instead.
                  start: clip.isImage ? null : origin + delta(dx) * clip.speed,
                  merge: 'drag$drags',
                ),
              ),
              _edge(
                right: true,
                visible: true,
                label: 'Trim the end',
                onStart: () => startDrag(clip.trimEnd),
                onUpdate: (dx) => studio.trimClip(
                  clip.id,
                  end: origin + delta(dx) * clip.speed,
                  merge: 'drag$drags',
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// Puts a dragged clip between the neighbours it was let go over.
  void drop(Placed entry, List<Placed> all) {
    double middle(Placed p) =>
        x(p.at) + p.clip.length.inMicroseconds / 2e6 * pixels;
    final at = middle(entry) + movedBy;
    final to = all
        .where((p) => p.clip.id != entry.clip.id && middle(p) < at)
        .length;
    setState(() => moving = null);
    if (to != entry.index) studio.edit((p) => p.moveClip(entry.clip.id, to));
  }

  Widget _musicLane() {
    final music = studio.project.music;
    if (music == null) {
      return SizedBox(
        height: _musicHeight,
        child: InkWell(
          onTap: studio.addMusic,
          child: _emptyLane('~^~  CLICK TO ADD MUSIC'),
        ),
      );
    }
    final chosen = studio.selection is MusicSelection;
    return SizedBox(
      height: _musicHeight,
      child: Stack(
        children: [
          Positioned(
            left: x(music.at),
            width: max(20, music.length.inMicroseconds / 1e6 * pixels),
            top: 0,
            bottom: 0,
            child: Stack(
              children: [
                Positioned.fill(
                  child: MouseRegion(
                    cursor: SystemMouseCursors.grab,
                    child: GestureDetector(
                      onTap: () => studio.select(const MusicSelection()),
                      onHorizontalDragStart: (_) {
                        startDrag(music.at);
                        studio.select(const MusicSelection());
                      },
                      onHorizontalDragUpdate: (d) {
                        var at = origin + delta(d.delta.dx);
                        if (at < Duration.zero) at = Duration.zero;
                        studio.changeMusic(
                          music.copyWith(at: at),
                          merge: 'drag$drags',
                        );
                      },
                      onHorizontalDragEnd: (_) => endDrag(),
                      child: Container(
                        padding: const EdgeInsets.only(left: 10),
                        alignment: Alignment.centerLeft,
                        decoration: BoxDecoration(
                          border: Border.all(
                            color: chosen ? Tokens.text : Tokens.lineStrong,
                          ),
                        ),
                        child: Text(
                          '${music.muted ? '[MUTED] ' : ''}${music.name}  '
                          '${'~^~v' * 120}',
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.clip,
                          style: monoStyle(
                            size: 10,
                            color: music.muted ? Tokens.lineStrong : Tokens.text,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                if (chosen) ...[
                  _edge(
                    right: false,
                    visible: true,
                    label: 'Trim the start of the music',
                    onStart: () => startDrag(music.trimStart),
                    onUpdate: (dx) {
                      var from = origin + delta(dx) * music.speed;
                      final latest =
                          music.trimEnd - const Duration(milliseconds: 500);
                      if (from < Duration.zero) from = Duration.zero;
                      if (from > latest) from = latest;
                      studio.changeMusic(
                        music.copyWith(trimStart: from),
                        merge: 'drag$drags',
                      );
                    },
                  ),
                  _edge(
                    right: true,
                    visible: true,
                    label: 'Trim the end of the music',
                    onStart: () => startDrag(music.trimEnd),
                    onUpdate: (dx) {
                      var to = origin + delta(dx) * music.speed;
                      final earliest =
                          music.trimStart + const Duration(milliseconds: 500);
                      if (to > music.sourceDuration) to = music.sourceDuration;
                      if (to < earliest) to = earliest;
                      studio.changeMusic(
                        music.copyWith(trimEnd: to),
                        merge: 'drag$drags',
                      );
                    },
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Transport extends StatelessWidget {
  const _Transport({required this.studio, required this.onZoom});

  final StudioController studio;
  final ValueChanged<double> onZoom;

  @override
  Widget build(BuildContext context) {
    final project = studio.project;
    final idle = !studio.rendering;
    final over = project.timelineLength > project.outputLength;

    Widget tool(String glyph, String label, String hint, VoidCallback? run) =>
        Tooltip(
          message: hint,
          child: Springy(
            child: TextButton(
              style: TextButton.styleFrom(
                minimumSize: const Size(36, 34),
                padding: const EdgeInsets.symmetric(horizontal: 9),
              ),
              onPressed: run,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ExcludeSemantics(
                    child: Text(
                      glyph,
                      style: const TextStyle(fontFamily: Tokens.mono),
                    ),
                  ),
                  if (label.isNotEmpty) ...[
                    const SizedBox(width: 6),
                    Text(label),
                  ],
                ],
              ),
            ),
          ),
        );

    return SizedBox(
      height: 46,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: LayoutBuilder(
          builder: (context, box) => Row(
            children: [
              SizedBox(
                width: 116,
                child: AsciiButton(
                  studio.playing ? 'PAUSE' : 'PLAY',
                  glyph: studio.playing ? '||' : '|>',
                  height: 34,
                  hint: 'Space',
                  onPressed: idle ? studio.togglePlay : null,
                ),
              ),
              const SizedBox(width: 10),
              Text(
                '${formatTime(studio.position)} / '
                '${formatTime(project.outputLength)}',
                style: monoStyle(size: 13, color: Tokens.text),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      tool('-|-', 'SPLIT', 'Split at the playhead (S)',
                          idle ? studio.split : null),
                      tool(
                        'x',
                        'DELETE',
                        'Delete the selection (Del)',
                        idle && studio.selection != null
                            ? studio.deleteSelected
                            : null,
                      ),
                      if (over)
                        Padding(
                          padding: const EdgeInsets.only(left: 8),
                          child: OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(36, 28),
                            ),
                            onPressed: () => studio.edit(
                              (p) => p.copyWith(short: false),
                            ),
                            child: Text(
                              'CUTS AT 15 S · USE ALL '
                              '${formatTime(project.timelineLength)}',
                              style: labelStyle(size: 10, color: Tokens.text),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (box.maxWidth > 640) ...[
                tool('[o]', 'PNG', 'Save the picture at the playhead',
                    idle ? studio.exportFrame : null),
                tool('−', '', 'Zoom the timeline out', () => onZoom(1 / 1.5)),
                tool('+', '', 'Zoom the timeline in', () => onZoom(1.5)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Thumbnails across the kept part of a clip.
class _StripPainter extends CustomPainter {
  _StripPainter(this.clip, this.thumbnails);

  final Clip clip;
  final List<ui.Image?> thumbnails;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..drawRect(Offset.zero & size, Paint()..color = Tokens.raised)
      ..clipRect(Offset.zero & size);
    if (thumbnails.isEmpty) return;
    final tile = max(24.0, size.height * clip.width / clip.height);
    for (var left = 0.0; left < size.width; left += tile) {
      final middle = ((left + tile / 2) / size.width).clamp(0.0, 1.0);
      final at = clip.isImage
          ? 0.0
          : (clip.trimStart + (clip.trimEnd - clip.trimStart) * middle)
                    .inMicroseconds /
                max(1, clip.sourceDuration.inMicroseconds);
      final index = (at * thumbnails.length).floor().clamp(
        0,
        thumbnails.length - 1,
      );
      final image = thumbnails[index];
      if (image == null) continue;
      canvas.drawImageRect(
        image,
        Rect.fromLTWH(0, 0, image.width * 1.0, image.height * 1.0),
        Rect.fromLTWH(left, 0, tile, size.height),
        Paint()..filterQuality = FilterQuality.low,
      );
    }
  }

  // The list is filled in as thumbnails arrive, so always look again.
  @override
  bool shouldRepaint(_StripPainter old) => true;
}

class _RulerPainter extends CustomPainter {
  _RulerPainter(this.pixels);

  final double pixels;

  @override
  void paint(Canvas canvas, Size size) {
    const steps = [0.5, 1.0, 2.0, 5.0, 10.0, 30.0, 60.0, 300.0];
    final step = steps.firstWhere((s) => s * pixels >= 56, orElse: () => 600);
    final line = Paint()..color = Tokens.lineStrong;
    for (var i = 0; _gutter + i * step / 5 * pixels < size.width; i++) {
      final dx = _gutter + i * step / 5 * pixels;
      final major = i % 5 == 0;
      canvas.drawLine(
        Offset(dx, size.height - (major ? 7 : 3)),
        Offset(dx, size.height),
        line,
      );
      if (major) {
        final time = Duration(milliseconds: (i ~/ 5 * step * 1000).round());
        final label = TextPainter(
          text: TextSpan(text: formatTime(time), style: monoStyle(size: 9)),
          textDirection: TextDirection.ltr,
        )..layout();
        label.paint(canvas, Offset(dx + 3, 1));
        label.dispose();
      }
    }
  }

  @override
  bool shouldRepaint(_RulerPainter old) => old.pixels != pixels;
}

class _PlayheadPainter extends CustomPainter {
  const _PlayheadPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = Tokens.text;
    final middle = size.width / 2;
    canvas
      ..drawRect(Rect.fromLTWH(middle - 0.5, 0, 1, size.height), paint)
      ..drawPath(
        Path()
          ..moveTo(middle - 5, 0)
          ..lineTo(middle + 5, 0)
          ..lineTo(middle, 7)
          ..close(),
        paint,
      );
  }

  @override
  bool shouldRepaint(_PlayheadPainter old) => false;
}
