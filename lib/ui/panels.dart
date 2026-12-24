import 'dart:ui' as ui;

import 'package:flutter/material.dart' hide Clip;
import 'package:flutter/scheduler.dart';

import '../media/media.dart';
import '../project/addons.dart';
import '../project/project.dart';
import '../studio_controller.dart';
import 'motion.dart';
import 'style_panel.dart';
import 'theme.dart';

/// Colours for add-ons and text.
const layerColours = [
  0xFFFFFFFF,
  0xFFFF4D6D,
  0xFFFBBF24,
  0xFF4ADE80,
  0xFF22D3EE,
  0xFF7AA2F7,
  0xFFC084FC,
  0xFF000000,
];

/// The tool column: a rail of ASCII icons and the chosen tool beside it.
class ToolColumn extends StatelessWidget {
  const ToolColumn({super.key, required this.studio, this.horizontal = false});

  final StudioController studio;

  /// Tabs across the top instead of down the side, for narrow windows.
  final bool horizontal;

  @override
  Widget build(BuildContext context) {
    final body = IgnorePointer(
      ignoring: studio.rendering,
      child: AnimatedOpacity(
        duration: Tokens.fast,
        opacity: studio.rendering ? 0.4 : 1,
        child: AnimatedSwitcher(
          duration: motionTime(context, 260),
          switchInCurve: Curves.easeOutCubic,
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position: Tween(
                begin: const Offset(-0.04, 0),
                end: Offset.zero,
              ).animate(animation),
              child: child,
            ),
          ),
          layoutBuilder: (current, previous) => Stack(
            fit: StackFit.expand,
            children: [...previous, ?current],
          ),
          child: KeyedSubtree(
            key: ValueKey(studio.panel),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
                  child: ScrambleText(
                    studio.panel.label,
                    style: labelStyle(
                      size: 15,
                      color: Tokens.text,
                      spacing: 3,
                    ),
                  ),
                ),
                Expanded(child: _panel()),
              ],
            ),
          ),
        ),
      ),
    );
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: Tokens.surface,
        border: Border(right: BorderSide(color: Tokens.line)),
      ),
      child: horizontal
          ? Column(
              children: [
                _Rail(studio: studio, horizontal: true),
                Expanded(child: body),
              ],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Rail(studio: studio, horizontal: false),
                Expanded(child: body),
              ],
            ),
    );
  }

  Widget _panel() => switch (studio.panel) {
    Panel.media => _MediaPanel(studio),
    Panel.edit => _EditPanel(studio),
    Panel.style => StylePanel(studio: studio),
    Panel.addons => _AddonPanel(studio),
    Panel.text => _TextPanel(studio),
    Panel.audio => _AudioPanel(studio),
  };
}

class _Rail extends StatelessWidget {
  const _Rail({required this.studio, required this.horizontal});

  final StudioController studio;
  final bool horizontal;

  static const _item = 54.0;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        // Shrink the items when the column is too short for all of them.
        final room = horizontal ? box.maxWidth : box.maxHeight;
        final extent = (room / Panel.values.length).clamp(0.0, _item);
        final at = studio.panel.index * extent;
        return Container(
          width: horizontal ? null : 64,
          height: horizontal ? 46 : null,
          decoration: BoxDecoration(
            border: Border(
              right: horizontal
                  ? BorderSide.none
                  : const BorderSide(color: Tokens.line),
              bottom: horizontal
                  ? const BorderSide(color: Tokens.line)
                  : BorderSide.none,
            ),
          ),
          child: Stack(
            children: [
              // The highlight travels between tools on a spring.
              AnimatedPositioned(
                duration: motionTime(context),
                curve: const SpringCurve(),
                left: horizontal ? at : 0,
                top: horizontal ? 0 : at,
                width: horizontal ? extent : 63,
                height: horizontal ? 45 : extent,
                child: const ColoredBox(color: Tokens.text),
              ),
              Flex(
                direction: horizontal ? Axis.horizontal : Axis.vertical,
                children: [
                  for (final panel in Panel.values)
                    SizedBox(
                      width: horizontal ? extent : 63,
                      height: horizontal ? 45 : extent,
                      child: Semantics(
                        button: true,
                        selected: studio.panel == panel,
                        child: InkWell(
                          onTap: () => studio.showPanel(panel),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                ExcludeSemantics(
                                  child: Text(
                                    panel.glyph,
                                    style: monoStyle(
                                      size: 14,
                                      color: studio.panel == panel
                                          ? Tokens.canvas
                                          : Tokens.text,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  panel.label,
                                  style: labelStyle(
                                    size: 9,
                                    spacing: 0.8,
                                    color: studio.panel == panel
                                        ? Tokens.canvas
                                        : Tokens.muted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

const _padding = EdgeInsets.fromLTRB(16, 6, 16, 20);

Widget _hint(String text) =>
    Text(text, style: const TextStyle(color: Tokens.muted, fontSize: 12));

Widget _heading(String text) => Padding(
  padding: const EdgeInsets.only(top: 14, bottom: 8),
  child: Text(text, style: labelStyle(color: Tokens.text)),
);

class _MediaPanel extends StatelessWidget {
  const _MediaPanel(this.studio);

  final StudioController studio;

  @override
  Widget build(BuildContext context) {
    final clips = studio.project.clips;
    return ListView(
      padding: _padding,
      children: [
        AsciiButton(
          videoSupported ? 'ADD VIDEOS / PICTURES' : 'ADD PICTURES',
          glyph: '+',
          primary: true,
          hint: 'Ctrl+I',
          onPressed: studio.addMedia,
        ),
        const SizedBox(height: 8),
        AsciiButton(
          'BLANK CARD',
          glyph: '[ ]',
          hint: 'A black card for titles and add-ons',
          onPressed: studio.addBlank,
        ),
        _heading(
          '${clips.length} ${clips.length == 1 ? 'CLIP' : 'CLIPS'} -> ONE VIDEO',
        ),
        _hint('They join in this order. Drag them on the timeline to move.'),
        const SizedBox(height: 8),
        for (final (index, clip) in clips.indexed)
          PopIn(
            key: ValueKey(clip.id),
            child: _ClipRow(studio: studio, clip: clip, index: index),
          ),
      ],
    );
  }
}

class _ClipRow extends StatelessWidget {
  const _ClipRow({
    required this.studio,
    required this.clip,
    required this.index,
  });

  final StudioController studio;
  final Clip clip;
  final int index;

  @override
  Widget build(BuildContext context) {
    final thumbnail = studio.thumbnails[clip.path]?.firstOrNull;
    final last = studio.project.clips.length - 1;
    Widget move(String glyph, String label, int to, bool enabled) => Tooltip(
      message: label,
      child: InkWell(
        onTap: enabled
            ? () => studio.edit((p) => p.moveClip(clip.id, to))
            : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          child: Text(
            glyph,
            style: monoStyle(color: enabled ? Tokens.text : Tokens.line),
          ),
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: () => studio.select(ClipSelection(clip.id)),
          child: Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              border: Border.all(
                color: studio.selectedClip?.id == clip.id
                    ? Tokens.text
                    : Tokens.line,
              ),
              borderRadius: BorderRadius.circular(Tokens.radius),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 48,
                  height: 32,
                  child: thumbnail == null
                      ? const ColoredBox(color: Tokens.raised)
                      : RawImage(image: thumbnail, fit: BoxFit.cover),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        clip.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12),
                      ),
                      Text(formatTime(clip.length), style: monoStyle()),
                    ],
                  ),
                ),
                move('↑', 'Move earlier', index - 1, index > 0),
                move('↓', 'Move later', index + 1, index < last),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _EditPanel extends StatelessWidget {
  const _EditPanel(this.studio);

  final StudioController studio;

  @override
  Widget build(BuildContext context) {
    final clip = studio.selectedClip;
    if (clip == null) {
      return ListView(
        padding: _padding,
        children: [
          _hint('Click a clip on the timeline to trim it, slow it down, zoom, '
              'fade or split it.'),
        ],
      );
    }
    final total = clip.sourceDuration.inMicroseconds / 1e6;
    final from = clip.trimStart.inMicroseconds / 1e6;
    final to = clip.trimEnd.inMicroseconds / 1e6;
    Duration micros(double seconds) =>
        Duration(microseconds: (seconds * 1e6).round());
    void change(Clip next, [String? merge]) =>
        studio.changeClip(next, merge: merge);

    return ListView(
      padding: _padding,
      children: [
        Text(
          clip.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 12),
        ),
        Text(formatTime(clip.length), style: monoStyle(size: 28, color: Tokens.text)),
        if (clip.isImage) ...[
          LabelledSlider(
            label: 'LASTS',
            value: to,
            min: 0.5,
            max: to > 30 ? to : 30,
            text: '${to.toStringAsFixed(1)} s',
            onChanged: (v) =>
                studio.trimClip(clip.id, end: micros(v), merge: 'trim'),
          ),
        ] else ...[
          _heading('TRIM'),
          RangeSlider(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            min: 0,
            max: total,
            values: RangeValues(from.clamp(0, total), to.clamp(0, total)),
            onChanged: (v) {
              if ((v.start - from).abs() > 0.001) {
                studio.trimClip(clip.id, start: micros(v.start), merge: 'in');
              } else {
                studio.trimClip(clip.id, end: micros(v.end), merge: 'out');
              }
            },
          ),
          Row(
            children: [
              Text('IN ${formatTime(clip.trimStart)}', style: monoStyle()),
              const Spacer(),
              Text(
                'OUT ${formatTime(clip.trimEnd)} OF '
                '${formatTime(clip.sourceDuration)}',
                style: monoStyle(),
              ),
            ],
          ),
          _heading('SPEED'),
          ChipRow<double>(
            options: {
              for (final s in speeds)
                s: '${s == s.roundToDouble() ? s.toInt() : s}×',
            },
            selected: clip.speed,
            onSelected: (s) => change(clip.copyWith(speed: s)),
          ),
          if (clip.speed < 1) ...[
            const SizedBox(height: 6),
            _hint('Slow motion repeats frames; it does not invent new ones.'),
          ],
        ],
        _heading('ZOOM'),
        ChipRow<ZoomMode>(
          options: const {
            ZoomMode.none: 'NONE',
            ZoomMode.zoomIn: 'IN',
            ZoomMode.zoomOut: 'OUT',
            ZoomMode.punch: 'PUNCH',
          },
          selected: clip.zoom,
          onSelected: (z) => change(clip.copyWith(zoom: z)),
        ),
        if (clip.zoom != ZoomMode.none) ...[
          const SizedBox(height: 8),
          LabelledSlider(
            label: 'AMOUNT',
            value: clip.zoomAmount,
            min: 1.05,
            max: 2,
            text: '${clip.zoomAmount.toStringAsFixed(2)}×',
            onChanged: (v) => change(clip.copyWith(zoomAmount: v), 'zoom'),
          ),
        ],
        _heading('FADE'),
        LabelledSlider(
          label: 'FADE IN',
          value: clip.fadeIn,
          min: 0,
          max: 2,
          text: '${clip.fadeIn.toStringAsFixed(1)} s',
          onChanged: (v) => change(clip.copyWith(fadeIn: v), 'fadeIn'),
        ),
        LabelledSlider(
          label: 'FADE OUT',
          value: clip.fadeOut,
          min: 0,
          max: 2,
          text: '${clip.fadeOut.toStringAsFixed(1)} s',
          onChanged: (v) => change(clip.copyWith(fadeOut: v), 'fadeOut'),
        ),
        _heading('FRAME'),
        ChipRow<FitMode>(
          options: const {FitMode.fit: 'FIT ALL', FitMode.fill: 'FILL FRAME'},
          selected: clip.fit,
          onSelected: (f) => change(clip.copyWith(fit: f)),
        ),
        if (clip.hasAudio) ...[
          _heading('CLIP SOUND'),
          _SwitchRow(
            label: 'MUTE THIS CLIP',
            value: clip.muted,
            onChanged: (v) => change(clip.copyWith(muted: v)),
          ),
          LabelledSlider(
            label: 'VOLUME',
            value: clip.volume,
            min: 0,
            max: 2,
            text: '${(clip.volume * 100).round()}%',
            onChanged: clip.muted
                ? null
                : (v) => change(clip.copyWith(volume: v), 'volume'),
          ),
          const SizedBox(height: 8),
          ..._soundActions(context, studio),
        ],
        const SizedBox(height: 14),
        AsciiButton(
          'SPLIT AT PLAYHEAD',
          glyph: '-|-',
          hint: 'S',
          onPressed: studio.split,
        ),
        const SizedBox(height: 8),
        AsciiButton(
          'DUPLICATE',
          glyph: '++',
          hint: 'Ctrl+D',
          onPressed: studio.duplicateSelected,
        ),
        const SizedBox(height: 8),
        AsciiButton(
          'DELETE CLIP',
          glyph: 'x',
          hint: 'Delete',
          onPressed: studio.deleteSelected,
        ),
      ],
    );
  }
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Row(
      children: [
        Expanded(child: Text(label, style: labelStyle())),
        Switch(value: value, onChanged: onChanged),
      ],
    ),
  );
}

/// Timing, size and colour of whichever add-on or text is selected.
class _LayerControls extends StatelessWidget {
  const _LayerControls({required this.studio, required this.layer});

  final StudioController studio;
  final Layer layer;

  @override
  Widget build(BuildContext context) {
    final total = studio.project.outputLength.inMicroseconds / 1e6;
    final at = layer.at.inMicroseconds / 1e6;
    final length = layer.length.inMicroseconds / 1e6;
    Duration micros(double seconds) =>
        Duration(microseconds: (seconds * 1e6).round());
    void change(Layer next, String merge) =>
        studio.changeLayer(next, merge: '$merge${layer.id}');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LabelledSlider(
          label: 'STARTS AT',
          value: at,
          min: 0,
          max: total > at ? total : at,
          text: formatTime(layer.at),
          onChanged: (v) => change(layer.change(at: micros(v)), 'at'),
        ),
        LabelledSlider(
          label: 'LASTS',
          value: length,
          min: 0.5,
          max: total > 10 ? total : 10,
          text: '${length.toStringAsFixed(1)} s',
          onChanged: (v) => change(layer.change(length: micros(v)), 'length'),
        ),
        LabelledSlider(
          label: 'SIZE',
          value: layer.size,
          min: 0.04,
          max: 1,
          text: '${(layer.size * 100).round()}%',
          onChanged: (v) => change(layer.change(size: v), 'size'),
        ),
        if (layer case final MediaLayer media) ...[
          Text('BACKGROUND', style: labelStyle()),
          const SizedBox(height: 6),
          ChipRow<AddonBlend>(
            columns: 2,
            options: {for (final b in AddonBlend.values) b: b.label},
            selected: media.blend,
            onSelected: (b) => change(media.change(blend: b), 'blend'),
          ),
        ] else ...[
        Text('COLOUR', style: labelStyle()),
        const SizedBox(height: 6),
        Wrap(
          spacing: 4,
          runSpacing: 4,
          children: [
            for (final colour in layerColours)
              Springy(
                lift: true,
                child: Semantics(
                  button: true,
                  selected: layer.colour == colour,
                  label: 'Colour ${colour.toRadixString(16).substring(2)}',
                  child: InkWell(
                    onTap: () => change(layer.change(colour: colour), 'colour'),
                    child: Container(
                      width: 24,
                      height: 24,
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: layer.colour == colour
                              ? Tokens.text
                              : Tokens.line,
                        ),
                      ),
                      child: ColoredBox(color: Color(colour)),
                    ),
                  ),
                ),
              ),
          ],
        ),
        ],
        const SizedBox(height: 8),
        _hint('Drag it on the preview to place it.'),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: AsciiButton(
                'COPY',
                hint: 'Ctrl+D',
                height: 34,
                onPressed: studio.duplicateSelected,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: AsciiButton(
                'REMOVE',
                hint: 'Delete',
                height: 34,
                onPressed: studio.deleteSelected,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// The person's own add-ons first, then the built-in ASCII drawings.
class _AddonPanel extends StatefulWidget {
  const _AddonPanel(this.studio);

  final StudioController studio;

  @override
  State<_AddonPanel> createState() => _AddonPanelState();
}

class _AddonPanelState extends State<_AddonPanel>
    with SingleTickerProviderStateMixin {
  /// Seconds since the panel opened, driving every card.
  final clock = ValueNotifier(1.2);
  late final Ticker ticker = createTicker(
    (elapsed) => clock.value = elapsed.inMilliseconds / 1000 + 1.2,
  );

  /// How long the next add-on will last; null uses each one's own.
  double? lasts;

  /// Whether the built-in drawings are unfolded.
  var builtIns = false;

  void animate() {
    if (!builtIns || stillness(context)) {
      ticker.stop();
    } else if (!ticker.isActive) {
      ticker.start();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    animate();
  }

  @override
  void dispose() {
    ticker.dispose();
    clock.dispose();
    super.dispose();
  }

  Duration? get wanted => switch (lasts) {
    final seconds? => Duration(milliseconds: (seconds * 1000).round()),
    null => null,
  };

  void add(AddonKind kind) => widget.studio.addLayer(
    (id, at) => AddonLayer(
      id: id,
      kind: kind,
      at: at,
      length: wanted ?? addonDefaultLength(kind),
      y: kind == AddonKind.grass ? 0.85 : 0.5,
      size: switch (kind) {
        AddonKind.rain || AddonKind.confetti => 0.9,
        AddonKind.grass => 0.28,
        _ => 0.34,
      },
    ),
  );

  Future<void> remove(AddonAsset asset) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Tokens.surface,
        shape: const RoundedRectangleBorder(
          side: BorderSide(color: Tokens.lineStrong),
        ),
        title: Text(
          'REMOVE THIS ADD-ON?',
          style: labelStyle(size: 15, color: Tokens.text),
        ),
        content: Text(
          '"${asset.name}" leaves your add-ons and this edit. The file you '
          'uploaded it from is not touched.',
        ),
        actions: [
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.pop(context, false),
            child: const Text('KEEP IT'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('REMOVE'),
          ),
        ],
      ),
    );
    if (yes ?? false) await widget.studio.removeUpload(asset);
  }

  Widget grid(List<Widget> children) => SliverPadding(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
    sliver: SliverGrid.count(
      crossAxisCount: 2,
      mainAxisSpacing: 8,
      crossAxisSpacing: 8,
      childAspectRatio: 1.2,
      children: children,
    ),
  );

  Widget dragged(String name) => Material(
    type: MaterialType.transparency,
    child: Text(name, style: monoStyle(size: 13, color: Tokens.text)),
  );

  @override
  Widget build(BuildContext context) {
    final studio = widget.studio;
    final selected = studio.selectedLayer;
    final uploads = studio.library.items;
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
          sliver: SliverList.list(
            children: [
              if (selected != null && selected is! TextLayer) ...[
                Text(
                  selected.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: monoStyle(size: 13, color: Tokens.text),
                ),
                const SizedBox(height: 8),
                _LayerControls(studio: studio, layer: selected),
                _heading('ADD ANOTHER'),
              ],
              LabelledSlider(
                label: 'NEW ONES LAST',
                value: lasts ?? 3,
                min: 0.5,
                max: 15,
                text: lasts == null ? 'AUTO' : '${lasts!.toStringAsFixed(1)} s',
                onChanged: (v) => setState(() => lasts = v),
              ),
              _heading('MY ADD-ONS'),
              AsciiButton(
                'UPLOAD ADD-ON',
                glyph: '+',
                primary: true,
                onPressed: studio.library.supported
                    ? studio.uploadAddons
                    : null,
              ),
              const SizedBox(height: 8),
              _hint(
                !studio.library.supported
                    ? 'Your own add-ons need the desktop app.'
                    : uploads.isEmpty
                    ? 'Short GIF, MP4, MOV or WebM clips. They are kept here '
                          'for next time and take on the style.'
                    : 'Click to add at the playhead, or drag onto the '
                          'preview.',
              ),
            ],
          ),
        ),
        grid([
          for (final asset in uploads)
            PopIn(
              key: ValueKey(asset.file),
              child: Draggable<AddonAsset>(
                data: asset,
                feedback: dragged(asset.name),
                child: _UploadCard(
                  asset: asset,
                  picture: studio.addonThumbnails[asset.file],
                  onTap: () => studio.placeAddon(asset, length: wanted),
                  onRemove: () => remove(asset),
                ),
              ),
            ),
        ]),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          sliver: SliverToBoxAdapter(
            child: AsciiButton(
              'BUILT-IN DRAWINGS',
              glyph: builtIns ? '-' : '+',
              onPressed: () {
                setState(() => builtIns = !builtIns);
                animate();
              },
            ),
          ),
        ),
        if (builtIns)
          grid([
            for (final kind in AddonKind.values)
              Draggable<AddonKind>(
                data: kind,
                feedback: dragged(kind.label),
                child: _AddonCard(
                  kind: kind,
                  clock: clock,
                  onTap: () => add(kind),
                ),
              ),
          ]),
        const SliverPadding(padding: EdgeInsets.only(bottom: 20)),
      ],
    );
  }
}

/// One uploaded add-on, with its picture and a way to remove it.
class _UploadCard extends StatelessWidget {
  const _UploadCard({
    required this.asset,
    required this.picture,
    required this.onTap,
    required this.onRemove,
  });

  final AddonAsset asset;
  final ui.Image? picture;
  final VoidCallback onTap;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final seconds = asset.length.inMilliseconds / 1000;
    return Stack(
      fit: StackFit.expand,
      children: [
        Springy(
          lift: true,
          child: Semantics(
            button: true,
            label: 'Add ${asset.name}',
            child: InkWell(
              onTap: onTap,
              child: Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: Tokens.canvas,
                  border: Border.all(color: Tokens.line),
                  borderRadius: BorderRadius.circular(Tokens.radius),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: picture == null
                          ? Center(child: Text('[>]', style: monoStyle()))
                          : RawImage(image: picture, fit: BoxFit.contain),
                    ),
                    const SizedBox(height: 4),
                    ExcludeSemantics(
                      child: Text(
                        '${asset.name} · ${seconds.toStringAsFixed(1)}s',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: labelStyle(size: 9),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        Positioned(
          top: 0,
          right: 0,
          child: Tooltip(
            message: 'Remove ${asset.name}',
            child: InkWell(
              onTap: onRemove,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text('×', style: monoStyle(size: 18)),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _AddonCard extends StatelessWidget {
  const _AddonCard({
    required this.kind,
    required this.clock,
    required this.onTap,
  });

  final AddonKind kind;
  final ValueNotifier<double> clock;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Springy(
      lift: true,
      child: Semantics(
        button: true,
        label: 'Add ${kind.label}',
        child: InkWell(
          onTap: onTap,
          child: Container(
            decoration: BoxDecoration(
              color: Tokens.canvas,
              border: Border.all(color: Tokens.line),
              borderRadius: BorderRadius.circular(Tokens.radius),
            ),
            padding: const EdgeInsets.all(6),
            child: Column(
              children: [
                Expanded(
                  child: RepaintBoundary(
                    child: CustomPaint(
                      size: Size.infinite,
                      painter: _AddonPainter(kind, clock),
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                ExcludeSemantics(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(kind.label, style: labelStyle(size: 9)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AddonPainter extends CustomPainter {
  _AddonPainter(this.kind, this.clock) : super(repaint: clock);

  final AddonKind kind;
  final ValueNotifier<double> clock;

  /// Laid-out characters, kept because the same few repeat every frame.
  static final _letters = <(String, int, int), TextPainter>{};

  @override
  void paint(Canvas canvas, Size size) {
    final grid = addonGrid(kind);
    final cell = (size.width / grid.columns).clamp(
      0.0,
      size.height / grid.rows / 1.7,
    );
    final left = (size.width - grid.columns * cell) / 2;
    final top = (size.height - grid.rows * cell * 1.7) / 2;
    final length = addonDefaultLength(kind).inMilliseconds / 1000;
    final marks = addonMarks(kind, clock.value % length, length, 0xFFFFFFFF);
    for (final mark in marks) {
      final alpha = (mark.alpha * 4).ceil() * 64 - 1;
      final colour = (mark.colour & 0xFFFFFF) | (alpha << 24);
      final letter = _letters[(mark.char, colour, (cell * 10).round())] ??=
          TextPainter(
            text: TextSpan(
              text: mark.char,
              style: TextStyle(
                fontFamily: Tokens.mono,
                fontFamilyFallback: Tokens.monoFallback,
                fontSize: cell * 1.7,
                fontWeight: FontWeight.w700,
                color: Color(colour),
                height: 1,
              ),
            ),
            textDirection: TextDirection.ltr,
          )..layout();
      letter.paint(
        canvas,
        Offset(left + mark.column * cell, top + mark.row * cell * 1.7),
      );
    }
    if (_letters.length > 3000) _letters.clear();
  }

  @override
  bool shouldRepaint(_AddonPainter old) => old.kind != kind;
}

class _TextPanel extends StatefulWidget {
  const _TextPanel(this.studio);

  final StudioController studio;

  @override
  State<_TextPanel> createState() => _TextPanelState();
}

class _TextPanelState extends State<_TextPanel> {
  final controller = TextEditingController();
  var look = TextLook.banner;
  var motion = TextMotion.type;
  int? editing;

  TextLayer? get selected => switch (widget.studio.selectedLayer) {
    final TextLayer layer => layer,
    _ => null,
  };

  /// Points the text box at the selected text, if there is one.
  void sync() {
    final layer = selected;
    if (layer?.id != editing) {
      editing = layer?.id;
      controller.text = layer?.text ?? '';
    } else if (layer != null && layer.text != controller.text) {
      // Undo changed it underneath the box.
      if (controller.text.isNotEmpty) controller.text = layer.text;
    }
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void add() {
    final text = controller.text.trim().isEmpty
        ? 'YOUR TITLE'
        : controller.text.trim();
    widget.studio.addLayer(
      (id, at) => TextLayer(
        id: id,
        text: text,
        at: at,
        length: const Duration(seconds: 3),
        look: look,
        motion: motion,
        size: look == TextLook.banner || look == TextLook.dots ? 0.22 : 0.1,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    sync();
    final studio = widget.studio;
    final layer = selected;
    void change(TextLayer next, [String? merge]) =>
        studio.changeLayer(next, merge: merge);

    return ListView(
      padding: _padding,
      children: [
        TextField(
          controller: controller,
          minLines: 2,
          maxLines: 4,
          maxLength: 80,
          style: monoStyle(size: 15, color: Tokens.text),
          decoration: InputDecoration(
            labelText: layer == null ? 'TYPE YOUR TEXT' : 'EDIT THE TEXT',
            labelStyle: labelStyle(),
            counterStyle: monoStyle(size: 10),
          ),
          onChanged: (value) {
            final current = selected;
            if (current != null && value.trim().isNotEmpty) {
              change(current.change(text: value), 'words${current.id}');
            }
          },
        ),
        _heading('STYLE'),
        ChipRow<TextLook>(
          columns: 3,
          options: {for (final l in TextLook.values) l: l.label},
          selected: layer?.look ?? look,
          onSelected: (value) {
            setState(() => look = value);
            if (layer != null) change(layer.change(look: value));
          },
        ),
        _heading('MOVEMENT'),
        ChipRow<TextMotion>(
          columns: 3,
          options: {for (final m in TextMotion.values) m: m.label},
          selected: layer?.motion ?? motion,
          onSelected: (value) {
            setState(() => motion = value);
            if (layer != null) change(layer.change(motion: value));
          },
        ),
        const SizedBox(height: 14),
        if (layer == null)
          AsciiButton('ADD TEXT', glyph: '+', primary: true, onPressed: add)
        else ...[
          _LayerControls(studio: studio, layer: layer),
          const SizedBox(height: 8),
          AsciiButton(
            'NEW TEXT',
            glyph: '+',
            onPressed: () => studio.select(null),
          ),
        ],
      ],
    );
  }
}

/// Split a clip's sound onto the music track, or save it as a file.
List<Widget> _soundActions(BuildContext context, StudioController studio) => [
  AsciiButton(
    'SPLIT SOUND OFF',
    glyph: '~|~',
    hint: 'Move this clip\'s sound to the music track',
    onPressed: videoSupported ? () => _splitSound(context, studio) : null,
  ),
  const SizedBox(height: 8),
  AsciiButton(
    'SAVE SOUND AS FILE',
    glyph: '[~]',
    hint: 'MP3, M4A or WAV',
    onPressed: videoSupported ? studio.saveSoundFile : null,
  ),
];

/// There is one music track, so ask before putting something else on it.
Future<void> _splitSound(BuildContext context, StudioController studio) async {
  final music = studio.project.music;
  if (music != null) {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Tokens.surface,
        shape: const RoundedRectangleBorder(
          side: BorderSide(color: Tokens.lineStrong),
        ),
        title: Text(
          'REPLACE THE MUSIC?',
          style: labelStyle(size: 15, color: Tokens.text),
        ),
        content: Text(
          '"${music.name}" leaves the music track. Undo brings it back.',
        ),
        actions: [
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.pop(context, false),
            child: const Text('KEEP MUSIC'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('REPLACE'),
          ),
        ],
      ),
    );
    if (yes != true) return;
  }
  studio.splitSound();
}

class _AudioPanel extends StatelessWidget {
  const _AudioPanel(this.studio);

  final StudioController studio;

  @override
  Widget build(BuildContext context) {
    final music = studio.project.music;
    final clips = studio.project.clips;
    final voiced = clips.where((c) => c.hasAudio);
    Duration micros(double seconds) =>
        Duration(microseconds: (seconds * 1e6).round());

    return ListView(
      padding: _padding,
      children: [
        AsciiButton(
          music == null ? 'ADD MUSIC' : 'CHANGE MUSIC',
          glyph: '~^~',
          primary: music == null,
          onPressed: videoSupported ? studio.addMusic : null,
        ),
        if (videoSupported) ...[
          const SizedBox(height: 8),
          _hint('Pick a sound file, or a video to use its sound.'),
        ],
        if (!videoSupported) ...[
          const SizedBox(height: 8),
          _hint('Music needs the desktop app for now.'),
        ],
        if (music != null) ...[
          const SizedBox(height: 10),
          Text(
            music.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12),
          ),
          _heading('TRIM MUSIC'),
          RangeSlider(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            min: 0,
            max: music.sourceDuration.inMicroseconds / 1e6,
            values: RangeValues(
              music.trimStart.inMicroseconds / 1e6,
              music.trimEnd.inMicroseconds / 1e6,
            ),
            onChanged: (v) {
              if (v.end - v.start < 0.5) return;
              studio.changeMusic(
                music.copyWith(
                  trimStart: micros(v.start),
                  trimEnd: micros(v.end),
                ),
                merge: 'musicTrim',
              );
            },
          ),
          Row(
            children: [
              Text('IN ${formatTime(music.trimStart)}', style: monoStyle()),
              const Spacer(),
              Text('OUT ${formatTime(music.trimEnd)}', style: monoStyle()),
            ],
          ),
          const SizedBox(height: 10),
          LabelledSlider(
            label: 'STARTS AT',
            value: music.at.inMicroseconds / 1e6,
            min: 0,
            max: studio.project.outputLength.inMicroseconds / 1e6,
            text: formatTime(music.at),
            onChanged: (v) => studio.changeMusic(
              music.copyWith(at: micros(v)),
              merge: 'musicAt',
            ),
          ),
          _SwitchRow(
            label: 'MUTE MUSIC',
            value: music.muted,
            onChanged: (v) => studio.changeMusic(music.copyWith(muted: v)),
          ),
          LabelledSlider(
            label: 'VOLUME',
            value: music.volume,
            min: 0,
            max: 1.5,
            text: '${(music.volume * 100).round()}%',
            onChanged: music.muted
                ? null
                : (v) => studio.changeMusic(
                    music.copyWith(volume: v),
                    merge: 'musicVolume',
                  ),
          ),
          LabelledSlider(
            label: 'FADE OUT',
            value: music.fadeOut,
            min: 0,
            max: 4,
            text: '${music.fadeOut.toStringAsFixed(1)} s',
            onChanged: (v) => studio.changeMusic(
              music.copyWith(fadeOut: v),
              merge: 'musicFade',
            ),
          ),
          AsciiButton(
            'REMOVE MUSIC',
            glyph: 'x',
            onPressed: () => studio.edit((p) => p.copyWith(removeMusic: true)),
          ),
        ],
        if (voiced.isNotEmpty) ...[
          _heading('VIDEO SOUND'),
          if (studio.soundClip case final clip?) ...[
            Text(
              clip.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: monoStyle(),
            ),
            const SizedBox(height: 8),
            ..._soundActions(context, studio),
            const SizedBox(height: 8),
          ] else ...[
            _hint('Select a clip with sound to split or save it.'),
            const SizedBox(height: 8),
          ],
          _SwitchRow(
            label: 'MUTE ALL CLIPS',
            value: voiced.every((c) => c.muted),
            onChanged: (v) => studio.edit(
              (p) => p.copyWith(
                clips: [
                  for (final c in p.clips)
                    if (c.hasAudio) c.copyWith(muted: v) else c,
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}
