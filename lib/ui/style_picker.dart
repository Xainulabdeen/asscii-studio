import 'package:flutter/material.dart';

import '../project/project.dart';
import '../studio_controller.dart';
import 'motion.dart';
import 'theme.dart';

/// Asked once footage is in: which style is this for? Each ready style shows
/// the footage drawn its way.
class StylePicker extends StatelessWidget {
  const StylePicker({super.key, required this.studio});

  final StudioController studio;

  @override
  Widget build(BuildContext context) {
    return BlockSemantics(
      child: ColoredBox(
        color: Tokens.canvas.withValues(alpha: 0.97),
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 900),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Semantics(
                    header: true,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: ScrambleText(
                        'PICK A STYLE',
                        style: labelStyle(
                          size: 24,
                          color: Tokens.text,
                          spacing: 5,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Footage, text and add-ons are all drawn in it. '
                    'You can change it at any time.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Tokens.muted, fontSize: 12),
                  ),
                  const SizedBox(height: 20),
                  LayoutBuilder(
                    builder: (context, box) {
                      final columns = box.maxWidth >= 660 ? 3 : 2;
                      final width =
                          (box.maxWidth - 12 * (columns - 1)) / columns;
                      return Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        children: [
                          for (final style in VideoStyle.values)
                            SizedBox(
                              width: width,
                              child: PopIn(child: _Card(studio, style)),
                            ),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 20),
                  AsciiButton(
                    'KEEP ${studio.project.style.label}',
                    hint: 'Esc',
                    onPressed: studio.closeStylePicker,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card(this.studio, this.style);

  final StudioController studio;
  final VideoStyle style;

  @override
  Widget build(BuildContext context) {
    final selected = studio.project.style == style;
    final picture = studio.styleThumbnails[style];
    final card = Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: Tokens.surface,
        border: Border.all(
          color: selected ? Tokens.text : Tokens.line,
          width: selected ? 2 : 1,
        ),
        borderRadius: BorderRadius.circular(Tokens.radius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AspectRatio(
            aspectRatio: 16 / 9,
            child: ColoredBox(
              color: Tokens.canvas,
              child: !style.ready
                  ? Center(child: Text('· · ·  SOON  · · ·', style: monoStyle()))
                  : picture == null
                  ? const Center(child: AsciiSpinner())
                  : RawImage(image: picture, fit: BoxFit.cover),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            style.label,
            style: labelStyle(
              size: 12,
              color: style.ready ? Tokens.text : Tokens.muted,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            style.about,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Tokens.muted, fontSize: 11),
          ),
        ],
      ),
    );

    return Semantics(
      button: true,
      enabled: style.ready,
      selected: selected,
      label: style.ready ? style.label : '${style.label}, coming soon',
      excludeSemantics: true,
      onTap: style.ready ? () => studio.chooseStyle(style) : null,
      child: style.ready
          ? Springy(
              lift: true,
              child: InkWell(
                onTap: () => studio.chooseStyle(style),
                child: card,
              ),
            )
          : Opacity(opacity: 0.55, child: card),
    );
  }
}
