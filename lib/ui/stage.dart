import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart' hide Clip;

import '../media/media.dart';
import '../project/addons.dart';
import '../project/project.dart';
import '../studio_controller.dart';
import 'iso.dart';
import 'motion.dart';
import 'theme.dart';

/// The preview, where add-ons and text are also placed by dragging.
class Stage extends StatelessWidget {
  const Stage({super.key, required this.studio});

  final StudioController studio;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
          child: Row(
            children: [
              Text('PREVIEW', style: labelStyle(color: Tokens.text)),
              const SizedBox(width: 12),
              Text(formatTime(studio.position), style: monoStyle()),
              if (studio.loading > 0) ...[
                const SizedBox(width: 12),
                const AsciiSpinner(),
              ],
              const Spacer(),
              SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(
                    value: false,
                    label: Text(studio.project.style.label),
                  ),
                  const ButtonSegment(value: true, label: Text('ORIGINAL')),
                ],
                selected: {studio.showOriginal},
                onSelectionChanged: (s) => studio.setShowOriginal(s.first),
              ),
            ],
          ),
        ),
        Expanded(
          child: Stack(
            children: [
              const Positioned.fill(
                child: CustomPaint(painter: IsoGridPainter()),
              ),
              Positioned.fill(child: _picture()),
              if (studio.rendering)
                Positioned.fill(child: _RenderOverlay(studio: studio)),
            ],
          ),
        ),
      ],
    );
  }

  Widget _picture() {
    final image = studio.preview;
    if (image == null) {
      return Center(child: Text('READING…', style: labelStyle()));
    }
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Center(
        child: AspectRatio(
          aspectRatio: image.width / image.height,
          child: CustomPaint(
            foregroundPainter: const CornerMarksPainter(),
            child: LayoutBuilder(
              builder: (context, box) =>
                  _Canvas(studio: studio, size: box.biggest),
            ),
          ),
        ),
      ),
    );
  }
}

class _Canvas extends StatefulWidget {
  const _Canvas({required this.studio, required this.size});

  final StudioController studio;
  final Size size;

  @override
  State<_Canvas> createState() => _CanvasState();
}

class _CanvasState extends State<_Canvas> {
  Offset origin = Offset.zero;
  var drags = 0;

  /// Roughly the space a layer covers on screen.
  Size boxOf(Layer layer) {
    final height = layer.size * widget.size.height;
    final box = switch (layer) {
      AddonLayer(:final kind) => Size(
        height * addonGrid(kind).columns / (addonGrid(kind).rows * 1.7),
        height,
      ),
      TextLayer(:final text, :final look) => () {
        final lines = text.split('\n');
        final longest = lines.fold(1, (most, l) => max(most, l.length));
        final banner = look == TextLook.banner || look == TextLook.dots;
        return Size(
          height * longest * (banner ? 0.6 : 0.6),
          height * lines.length * (banner ? 1 : 1.4),
        );
      }(),
      MediaLayer(:final sourceWidth, :final sourceHeight) => Size(
        height * sourceWidth / sourceHeight,
        height,
      ),
    };
    return Size(
      box.width.clamp(24.0, widget.size.width),
      box.height.clamp(24.0, widget.size.height),
    );
  }

  @override
  Widget build(BuildContext context) {
    final studio = widget.studio;
    final size = widget.size;
    final shown = [
      for (final layer in studio.project.layers)
        if (layer.isShownAt(studio.position) ||
            studio.selectedLayer?.id == layer.id)
          layer,
    ];

    return DragTarget<Object>(
      onWillAcceptWithDetails: (details) =>
          details.data is AddonKind || details.data is AddonAsset,
      onAcceptWithDetails: (details) {
        final render = context.findRenderObject()! as RenderBox;
        final local = render.globalToLocal(details.offset);
        final at = Offset(
          (local.dx / size.width).clamp(0.0, 1.0),
          (local.dy / size.height).clamp(0.0, 1.0),
        );
        switch (details.data) {
          case AddonAsset asset:
            studio.placeAddon(asset, at: at);
          case AddonKind kind:
            studio.addLayer(
              (id, time) => AddonLayer(
                id: id,
                kind: kind,
                at: time,
                length: addonDefaultLength(kind),
                x: at.dx,
                y: at.dy,
              ),
            );
        }
      },
      builder: (context, dropping, _) => Stack(
        clipBehavior: ui.Clip.none,
        children: [
          Positioned.fill(
            child: Semantics(
              image: true,
              label: studio.showOriginal
                  ? 'Original frame'
                  : '${studio.project.style.label} preview',
              child: GestureDetector(
                onTap: () => studio.select(null),
                child: RawImage(image: studio.preview, fit: BoxFit.fill),
              ),
            ),
          ),
          if (dropping.isNotEmpty)
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border.all(color: Tokens.text, width: 2),
                  ),
                ),
              ),
            ),
          if (!studio.playing && !studio.rendering)
            for (final layer in shown) _handle(layer),
        ],
      ),
    );
  }

  Widget _handle(Layer layer) {
    final studio = widget.studio;
    final size = widget.size;
    final box = boxOf(layer);
    final chosen = studio.selectedLayer?.id == layer.id;
    return Positioned(
      key: ValueKey(layer.id),
      left: layer.x * size.width - box.width / 2,
      top: layer.y * size.height - box.height / 2,
      width: box.width,
      height: box.height,
      child: Semantics(
        label: 'Move ${layer.title}',
        child: MouseRegion(
          cursor: SystemMouseCursors.move,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => studio.select(LayerSelection(layer.id)),
            onPanStart: (_) {
              studio.select(LayerSelection(layer.id));
              origin = Offset(layer.x, layer.y);
              drags++;
            },
            onPanUpdate: (d) {
              origin += Offset(
                d.delta.dx / size.width,
                d.delta.dy / size.height,
              );
              studio.changeLayer(
                layer.change(
                  x: origin.dx.clamp(0.0, 1.0),
                  y: origin.dy.clamp(0.0, 1.0),
                ),
                merge: 'place$drags',
              );
            },
            child: chosen
                ? const PopIn(
                    child: CustomPaint(painter: CornerMarksPainter()),
                  )
                : null,
          ),
        ),
      ),
    );
  }
}

class _RenderOverlay extends StatelessWidget {
  const _RenderOverlay({required this.studio});

  final StudioController studio;

  @override
  Widget build(BuildContext context) {
    final progress = studio.progress ?? 0;
    return ColoredBox(
      color: Tokens.canvas.withValues(alpha: 0.92),
      child: Center(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ExcludeSemantics(
                  child: CustomPaint(
                    size: const Size(150, 200),
                    painter: FrameStackPainter(progress),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  (progress * 100).floor().toString().padLeft(3, '0'),
                  style: monoStyle(size: 64, color: Tokens.text),
                ),
                Text(studio.stage.toUpperCase(), style: labelStyle()),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
