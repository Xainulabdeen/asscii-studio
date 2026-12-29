import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../engine/ascii_renderer.dart';
import '../engine/ascii_settings.dart';
import '../engine/comic.dart';
import '../engine/cyber.dart';
import '../engine/retro.dart';
import '../media/media.dart';
import '../project/project.dart';
import '../studio_controller.dart';
import 'motion.dart';
import 'theme.dart';

const _presets = {
  'Classic': ' .:-=+*#%@',
  'Blocks': ' ░▒▓█',
  'Binary': ' 01',
  'Dots': ' ·•●',
};

/// Colours for the exported picture. The app itself stays black and white.
const _tints = {
  'White': 0xFFFFFFFF,
  'Green': 0xFF4ADE80,
  'Amber': 0xFFFBBF24,
  'Cyan': 0xFF22D3EE,
  'Pink': 0xFFF472B6,
};

const _backgrounds = {
  'Black': 0xFF000000,
  'Navy': 0xFF0B1026,
  'Paper': 0xFFF4F1EA,
  'White': 0xFFFFFFFF,
};

/// Every choice about the look, applied to the preview as it changes.
class StylePanel extends StatefulWidget {
  const StylePanel({super.key, required this.studio});

  final StudioController studio;

  @override
  State<StylePanel> createState() => _StylePanelState();
}

class _StylePanelState extends State<StylePanel> {
  late final text = TextEditingController(
    text: widget.studio.project.settings.characters,
  );

  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final studio = widget.studio;
    final settings = studio.project.settings;
    final project = studio.project;
    final preset = _presets.entries
        .where((e) => e.value == settings.characters)
        .map((e) => e.key)
        .firstOrNull;

    final chooser = Padding(
      padding: const EdgeInsets.fromLTRB(
        Tokens.space4,
        Tokens.space2,
        Tokens.space4,
        Tokens.space3,
      ),
      child: AsciiButton(
        '${project.style.label}  ·  CHANGE',
        glyph: '<>',
        onPressed: studio.openStylePicker,
      ),
    );
    final output = _Section(
      title: 'OUTPUT',
      summary:
          '${project.aspect.label} · '
          '${const {854: '480P', 1280: '720P', 1920: '1080P'}[project.resolution]}'
          ' · ${project.fps} FPS',
      child: _output(studio),
    );

    final look = switch (project.style) {
      VideoStyle.comic => _comic(studio),
      VideoStyle.retro => _retro(studio),
      VideoStyle.cyberpunk => _cyber(studio),
      _ => null,
    };
    if (look != null) {
      return ListView(
        padding: EdgeInsets.zero,
        children: [chooser, look, output],
      );
    }
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        chooser,
        _detail(studio, settings),
        _Section(
          title: 'CHARACTERS',
          summary: (preset ?? 'Custom').toUpperCase(),
          initiallyOpen: true,
          child: _characters(studio, settings),
        ),
        _Section(
          title: 'COLOUR',
          summary: switch (settings.colorMode) {
            ColorMode.original => 'ORIGINAL',
            ColorMode.tint => _hex(settings.tint),
            ColorMode.mono => 'MONO',
          },
          child: _colour(studio, settings),
        ),
        _Section(
          title: 'TONE',
          summary:
              '${settings.contrast.toStringAsFixed(1)}×'
              '${settings.invert ? ' INV' : ''}',
          child: _tone(studio, settings),
        ),
        output,
      ],
    );
  }

  Widget _retro(StudioController studio) {
    final retro = studio.project.retro;
    Widget amount(
      String label,
      double value,
      RetroSettings Function(double) change,
    ) => LabelledSlider(
      label: label,
      value: value,
      min: 0,
      max: 1,
      text: '${(value * 100).round()}%',
      onChanged: (v) => studio.updateRetro(change(v)),
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Tokens.space4,
        0,
        Tokens.space4,
        Tokens.space4,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('LOOK', style: labelStyle(color: Tokens.text)),
          const SizedBox(height: Tokens.space2),
          LayoutBuilder(
            builder: (context, box) => Wrap(
              spacing: Tokens.space2,
              runSpacing: Tokens.space2,
              children: [
                for (final look in RetroLook.values)
                  SizedBox(
                    width: (box.maxWidth - Tokens.space2) / 2,
                    child: _PaletteTile(
                      label: look.label,
                      colours: look.swatch,
                      selected: retro.look == look,
                      onTap: () => studio.updateRetro(retro.copyWith(look: look)),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: Tokens.space3),
          amount('CHUNKY PIXELS', retro.pixels, (v) => retro.copyWith(pixels: v)),
          amount('FLAT SHADING', retro.flat, (v) => retro.copyWith(flat: v)),
          amount('LOW POLY', retro.poly, (v) => retro.copyWith(poly: v)),
          amount('COLOUR GRADE', retro.colour, (v) => retro.copyWith(colour: v)),
          amount('DITHER', retro.dither, (v) => retro.copyWith(dither: v)),
          amount('GLOW', retro.glow, (v) => retro.copyWith(glow: v)),
          amount('TV SOFTNESS', retro.soft, (v) => retro.copyWith(soft: v)),
          amount('SCAN LINES', retro.scanlines, (v) => retro.copyWith(scanlines: v)),
        ],
      ),
    );
  }

  Widget _cyber(StudioController studio) {
    final cyber = studio.project.cyber;
    Widget amount(
      String label,
      double value,
      CyberSettings Function(double) change,
    ) => LabelledSlider(
      label: label,
      value: value,
      min: 0,
      max: 1,
      text: '${(value * 100).round()}%',
      onChanged: (v) => studio.updateCyber(change(v)),
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Tokens.space4,
        0,
        Tokens.space4,
        Tokens.space4,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('LOOK', style: labelStyle(color: Tokens.text)),
          const SizedBox(height: Tokens.space2),
          LayoutBuilder(
            builder: (context, box) => Wrap(
              spacing: Tokens.space2,
              runSpacing: Tokens.space2,
              children: [
                for (final look in CyberLook.values)
                  SizedBox(
                    width: (box.maxWidth - Tokens.space2) / 2,
                    child: _PaletteTile(
                      label: look.label,
                      colours: look.swatch,
                      selected: cyber.look == look,
                      onTap: () =>
                          studio.updateCyber(cyber.copyWith(look: look)),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: Tokens.space3),
          Text('DEPTH', style: labelStyle(color: Tokens.text)),
          if (DepthReader.available) ...[
            amount('DEPTH LAYERS', cyber.depth, (v) => cyber.copyWith(depth: v)),
            amount(
              '2.5D MOTION (PHOTOS)',
              cyber.drift,
              (v) => cyber.copyWith(drift: v),
            ),
            MergeSemantics(
              child: Row(
                children: [
                  Expanded(
                    child: Text('SHOW DEPTH MAP', style: labelStyle()),
                  ),
                  Switch(
                    value: cyber.showDepth,
                    onChanged: (v) =>
                        studio.updateCyber(cyber.copyWith(showDepth: v)),
                  ),
                ],
              ),
            ),
            const Text(
              'Read on this PC. Near things stay sharp; far things go darker '
              'and softer.',
              style: TextStyle(color: Tokens.muted, fontSize: 12),
            ),
          ] else
            const Text(
              'Depth layers need the Windows app and its depth model.',
              style: TextStyle(color: Tokens.muted, fontSize: 12),
            ),
          const SizedBox(height: Tokens.space3),
          Text('COLOUR AND EFFECTS', style: labelStyle(color: Tokens.text)),
          amount('NEON COLOUR', cyber.colour, (v) => cyber.copyWith(colour: v)),
          amount(
            'BLACK & WHITE DEPTH',
            cyber.shadows,
            (v) => cyber.copyWith(shadows: v),
          ),
          amount('FLAT SHADING', cyber.cel, (v) => cyber.copyWith(cel: v)),
          amount('INK LINES', cyber.ink, (v) => cyber.copyWith(ink: v)),
          amount('NEON GLOW', cyber.glow, (v) => cyber.copyWith(glow: v)),
          amount('COLOUR SPLIT', cyber.split, (v) => cyber.copyWith(split: v)),
          amount('GLITCH', cyber.glitch, (v) => cyber.copyWith(glitch: v)),
          amount(
            'INVERTED SHARDS',
            cyber.shards,
            (v) => cyber.copyWith(shards: v),
          ),
          amount(
            'INVERT FLASHES',
            cyber.invert,
            (v) => cyber.copyWith(invert: v),
          ),
          amount('MOTION TRAILS', cyber.echo, (v) => cyber.copyWith(echo: v)),
          amount(
            'SCAN LINES',
            cyber.scanlines,
            (v) => cyber.copyWith(scanlines: v),
          ),
          MergeSemantics(
            child: Row(
              children: [
                Expanded(child: Text('NEGATIVE', style: labelStyle())),
                Switch(
                  value: cyber.negative,
                  onChanged: (v) =>
                      studio.updateCyber(cyber.copyWith(negative: v)),
                ),
              ],
            ),
          ),
          const Text(
            'Swaps light and dark for the whole clip.',
            style: TextStyle(color: Tokens.muted, fontSize: 12),
          ),
        ],
      ),
    );
  }

  Widget _comic(StudioController studio) {
    final comic = studio.project.comic;
    Widget amount(
      String label,
      double value,
      ComicSettings Function(double) change,
    ) => LabelledSlider(
      label: label,
      value: value,
      min: 0,
      max: 1,
      text: '${(value * 100).round()}%',
      onChanged: (v) => studio.updateComic(change(v)),
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Tokens.space4,
        0,
        Tokens.space4,
        Tokens.space4,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('LOOK', style: labelStyle(color: Tokens.text)),
          const SizedBox(height: Tokens.space2),
          LayoutBuilder(
            builder: (context, box) => Wrap(
              spacing: Tokens.space2,
              runSpacing: Tokens.space2,
              children: [
                for (final palette in ComicPalette.values)
                  SizedBox(
                    width: (box.maxWidth - Tokens.space2) / 2,
                    child: _PaletteTile(
                      label: palette.label,
                      colours: palette.steps,
                      selected: comic.palette == palette,
                      onTap: () => studio.updateComic(
                        comic.copyWith(palette: palette),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: Tokens.space3),
          Text('SHAPES', style: labelStyle(color: Tokens.text)),
          amount('PIECE SIZE', comic.shapes, (v) => comic.copyWith(shapes: v)),
          amount('COLOUR', comic.colour, (v) => comic.copyWith(colour: v)),
          amount('PRINT DOTS', comic.dots, (v) => comic.copyWith(dots: v)),
          amount('INK LINES', comic.ink, (v) => comic.copyWith(ink: v)),
          const SizedBox(height: Tokens.space3),
          Text('SUBJECT AND BACKGROUND', style: labelStyle(color: Tokens.text)),
          if (DepthReader.available) ...[
            amount(
              'BACKGROUND SPLIT-OFF',
              comic.depth,
              (v) => comic.copyWith(depth: v),
            ),
            amount('RIM LIGHT', comic.rim, (v) => comic.copyWith(rim: v)),
            amount(
              'PAPER CUT-OUTS',
              comic.cutouts,
              (v) => comic.copyWith(cutouts: v),
            ),
            amount(
              'SKETCH LINES',
              comic.sketch,
              (v) => comic.copyWith(sketch: v),
            ),
            amount(
              '2.5D MOTION (PHOTOS)',
              comic.drift,
              (v) => comic.copyWith(drift: v),
            ),
            const Text(
              'Read on this PC. The subject is cut fine and lit from both '
              'sides; the background is cut large, recoloured and printed '
              'off register.',
              style: TextStyle(color: Tokens.muted, fontSize: 12),
            ),
          ] else
            const Text(
              'Telling the subject from the background needs the Windows app '
              'and its depth model.',
              style: TextStyle(color: Tokens.muted, fontSize: 12),
            ),
          const SizedBox(height: Tokens.space3),
          Text('PRINT AND MOTION', style: labelStyle(color: Tokens.text)),
          amount('COLOUR SPLIT', comic.shift, (v) => comic.copyWith(shift: v)),
          amount('GLITCH', comic.glitch, (v) => comic.copyWith(glitch: v)),
          MergeSemantics(
            child: Row(
              children: [
                Expanded(child: Text('MOVE ON TWOS', style: labelStyle())),
                Switch(
                  value: comic.onTwos,
                  onChanged: (v) =>
                      studio.updateComic(comic.copyWith(onTwos: v)),
                ),
              ],
            ),
          ),
          const Text(
            'Holds each picture for two frames, like hand-drawn animation.',
            style: TextStyle(color: Tokens.muted, fontSize: 12),
          ),
        ],
      ),
    );
  }

  Widget _detail(StudioController studio, AsciiSettings settings) {
    final size = studio.project.frameSize;
    var cells = '';
    {
      final width = cellWidthFor(size.width, settings.columns);
      final grid = gridFor(
        size.width,
        size.height,
        width,
        cellHeightFor(width),
      );
      cells = '${grid.columns} × ${grid.rows} CELLS';
    }
    return Container(
      padding: const EdgeInsets.fromLTRB(
        Tokens.space4,
        Tokens.space4,
        Tokens.space4,
        Tokens.space2,
      ),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: Tokens.line)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text('DETAIL', style: labelStyle(color: Tokens.text)),
              const Spacer(),
              Text(cells, style: monoStyle()),
            ],
          ),
          ExcludeSemantics(
            child: Text(
              settings.columns.toString().padLeft(3, '0'),
              style: monoStyle(
                size: 84,
                color: Tokens.text,
              ).copyWith(height: 1.1),
            ),
          ),
          Slider(
            padding: const EdgeInsets.symmetric(
              horizontal: Tokens.space2,
              vertical: Tokens.space2,
            ),
            min: AsciiSettings.minColumns.toDouble(),
            max: AsciiSettings.maxColumns.toDouble(),
            value: settings.columns.toDouble(),
            semanticFormatterCallback: (v) => '${v.round()} characters wide',
            onChanged: (v) {
              if (v.round() != settings.columns) {
                studio.update(settings.copyWith(columns: v.round()));
              }
            },
          ),
        ],
      ),
    );
  }

  Widget _characters(StudioController studio, AsciiSettings settings) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Tokens.space3,
      children: [
        LayoutBuilder(
          builder: (context, box) => Wrap(
            spacing: Tokens.space2,
            runSpacing: Tokens.space2,
            children: [
              for (final preset in _presets.entries)
                SizedBox(
                  width: (box.maxWidth - Tokens.space2) / 2,
                  child: _PresetTile(
                    name: preset.key.toUpperCase(),
                    sample: preset.value.trim(),
                    selected: settings.characters == preset.value,
                    onTap: () {
                      text.text = preset.value;
                      studio.update(
                        settings.copyWith(
                          characters: preset.value,
                          textMode: TextMode.shades,
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
        TextField(
          controller: text,
          maxLength: 64,
          style: monoStyle(size: 15, color: Tokens.text),
          decoration: InputDecoration(
            labelText: 'YOUR OWN TEXT',
            labelStyle: labelStyle(),
            counterStyle: monoStyle(size: 10),
          ),
          onChanged: (value) {
            if (value.isNotEmpty) {
              studio.update(settings.copyWith(characters: value));
            }
          },
        ),
        SegmentedButton<TextMode>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: TextMode.shades, label: Text('SHADING')),
            ButtonSegment(value: TextMode.words, label: Text('SPELL IT')),
          ],
          selected: {settings.textMode},
          onSelectionChanged: (s) =>
              studio.update(settings.copyWith(textMode: s.first)),
        ),
        Text(
          settings.textMode == TextMode.shades
              ? 'Brighter areas get heavier characters.'
              : 'Your text reads across the frame; brightness fades it.',
          style: const TextStyle(color: Tokens.muted, fontSize: 12),
        ),
      ],
    );
  }

  Widget _colour(StudioController studio, AsciiSettings settings) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Tokens.space3,
      children: [
        SegmentedButton<ColorMode>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: ColorMode.original, label: Text('ORIGINAL')),
            ButtonSegment(value: ColorMode.tint, label: Text('ONE COLOUR')),
            ButtonSegment(value: ColorMode.mono, label: Text('MONO')),
          ],
          selected: {settings.colorMode},
          onSelectionChanged: (s) =>
              studio.update(settings.copyWith(colorMode: s.first)),
        ),
        if (settings.colorMode == ColorMode.tint)
          _ColourPicker(
            name: 'TEXT',
            colours: _tints,
            selected: settings.tint,
            onSelected: (c) => studio.update(settings.copyWith(tint: c)),
          ),
        _ColourPicker(
          name: 'BACKGROUND',
          colours: _backgrounds,
          selected: settings.background,
          onSelected: (c) => studio.update(settings.copyWith(background: c)),
        ),
      ],
    );
  }

  Widget _tone(StudioController studio, AsciiSettings settings) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Tokens.space3,
      children: [
        Text('CONTRAST', style: labelStyle()),
        Slider(
          padding: const EdgeInsets.symmetric(horizontal: Tokens.space2),
          min: 0.5,
          max: 2.5,
          divisions: 20,
          value: settings.contrast,
          semanticFormatterCallback: (v) => '${v.toStringAsFixed(1)} times',
          onChanged: (v) {
            if (v != settings.contrast) {
              studio.update(settings.copyWith(contrast: v));
            }
          },
        ),
        MergeSemantics(
          child: Row(
            children: [
              Expanded(child: Text('INVERT LIGHT AND DARK', style: labelStyle())),
              Switch(
                value: settings.invert,
                onChanged: (v) => studio.update(settings.copyWith(invert: v)),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _output(StudioController studio) {
    final project = studio.project;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Tokens.space2,
      children: [
        Text('SHAPE', style: labelStyle()),
        ChipRow<Aspect>(
          options: {for (final a in Aspect.values) a: a.label},
          selected: project.aspect,
          onSelected: (a) => studio.edit((p) => p.copyWith(aspect: a)),
        ),
        Text('SIZE', style: labelStyle()),
        ChipRow<int>(
          options: const {854: '480P', 1280: '720P', 1920: '1080P'},
          selected: project.resolution,
          onSelected: (r) => studio.edit((p) => p.copyWith(resolution: r)),
        ),
        Text('SMOOTHNESS', style: labelStyle()),
        ChipRow<int>(
          options: const {
            12: '12 FPS',
            24: '24 FPS',
            30: '30 FPS',
            60: '60 FPS',
          },
          selected: project.fps,
          onSelected: (f) => studio.edit((p) => p.copyWith(fps: f)),
        ),
        Text('LENGTH', style: labelStyle()),
        ChipRow<bool>(
          options: const {true: 'UP TO 15 SEC', false: 'ANY LENGTH'},
          selected: project.short,
          onSelected: (v) => studio.edit((p) => p.copyWith(short: v)),
        ),
      ],
    );
  }
}

String _hex(int colour) =>
    '#${(colour & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

/// An accordion row, opened and closed with + and −.
class _Section extends StatefulWidget {
  const _Section({
    required this.title,
    required this.summary,
    required this.child,
    this.initiallyOpen = false,
  });

  final String title;
  final String summary;
  final Widget child;
  final bool initiallyOpen;

  @override
  State<_Section> createState() => _SectionState();
}

class _SectionState extends State<_Section> {
  late var open = widget.initiallyOpen;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return DecoratedBox(
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: Tokens.line)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            button: true,
            expanded: open,
            child: InkWell(
              onTap: () => setState(() => open = !open),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: Tokens.space4,
                  vertical: Tokens.space3,
                ),
                child: Row(
                  spacing: Tokens.space3,
                  children: [
                    Text(widget.title, style: labelStyle(color: Tokens.text)),
                    Expanded(
                      child: Text(
                        widget.summary,
                        textAlign: TextAlign.end,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: monoStyle(),
                      ),
                    ),
                    ExcludeSemantics(
                      child: Text(
                        open ? '−' : '+',
                        style: monoStyle(size: 18, color: Tokens.text),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          AnimatedSize(
            duration: still ? Duration.zero : Tokens.fast,
            alignment: Alignment.topCenter,
            child: open
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(
                      Tokens.space4,
                      Tokens.space1,
                      Tokens.space4,
                      Tokens.space4,
                    ),
                    child: widget.child,
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }
}

class _PresetTile extends StatelessWidget {
  const _PresetTile({
    required this.name,
    required this.sample,
    required this.selected,
    required this.onTap,
  });

  final String name;
  final String sample;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: name,
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: Tokens.space3,
            vertical: Tokens.space2,
          ),
          decoration: BoxDecoration(
            color: selected ? Tokens.raised : null,
            borderRadius: BorderRadius.circular(Tokens.radius),
            border: Border.all(color: selected ? Tokens.text : Tokens.line),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: Tokens.space1,
            children: [
              Text(name, style: labelStyle(size: 10)),
              Text(
                sample,
                maxLines: 1,
                softWrap: false,
                style: monoStyle(
                  size: 14,
                  color: Tokens.text,
                ).copyWith(letterSpacing: 3),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A colour set or grade, shown as five of its colours.
class _PaletteTile extends StatelessWidget {
  const _PaletteTile({
    required this.label,
    required this.colours,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final List<int> colours;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: Springy(
        lift: true,
        child: InkWell(
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.all(Tokens.space2),
            decoration: BoxDecoration(
              color: selected ? Tokens.raised : null,
              borderRadius: BorderRadius.circular(Tokens.radius),
              border: Border.all(color: selected ? Tokens.text : Tokens.line),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: Tokens.space1,
              children: [
                Text(label, style: labelStyle(size: 10)),
                SizedBox(
                  height: 10,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final colour in colours)
                        Expanded(child: ColoredBox(color: Color(colour))),
                    ],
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

/// Square swatches, plus a hex field for any other colour.
class _ColourPicker extends StatelessWidget {
  const _ColourPicker({
    required this.name,
    required this.colours,
    required this.selected,
    required this.onSelected,
  });

  final String name;
  final Map<String, int> colours;
  final int selected;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: Tokens.space2,
      children: [
        Text(name, style: labelStyle()),
        Row(
          children: [
            for (final entry in colours.entries)
              Padding(
                padding: const EdgeInsets.only(right: Tokens.space1),
                child: Tooltip(
                  message: entry.key,
                  child: Semantics(
                    button: true,
                    selected: selected == entry.value,
                    label: '$name ${entry.key}',
                    excludeSemantics: true,
                    onTap: () => onSelected(entry.value),
                    child: InkWell(
                      onTap: () => onSelected(entry.value),
                      child: Container(
                        width: 30,
                        height: 30,
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          border: Border.all(
                            color: selected == entry.value
                                ? Tokens.text
                                : Tokens.line,
                          ),
                        ),
                        child: ColoredBox(color: Color(entry.value)),
                      ),
                    ),
                  ),
                ),
              ),
            const SizedBox(width: Tokens.space2),
            Expanded(
              child: _HexField(
                label: '$name hex colour',
                value: selected,
                onChanged: onSelected,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _HexField extends StatefulWidget {
  const _HexField({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final int value;
  final ValueChanged<int> onChanged;

  @override
  State<_HexField> createState() => _HexFieldState();
}

class _HexFieldState extends State<_HexField> {
  late final controller = TextEditingController(text: _digits);

  String get _digits => _hex(widget.value).substring(1);

  @override
  void didUpdateWidget(_HexField old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value &&
        int.tryParse(controller.text, radix: 16) != (widget.value & 0xFFFFFF)) {
      controller.text = _digits;
    }
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: widget.label,
      child: TextField(
        controller: controller,
        style: monoStyle(size: 13, color: Tokens.text),
        decoration: InputDecoration(prefixText: '#', prefixStyle: monoStyle()),
        inputFormatters: [
          FilteringTextInputFormatter.allow(RegExp('[0-9a-fA-F]')),
          LengthLimitingTextInputFormatter(6),
        ],
        onChanged: (value) {
          if (value.length == 6) {
            widget.onChanged(0xFF000000 | int.parse(value, radix: 16));
          }
        },
      ),
    );
  }
}
