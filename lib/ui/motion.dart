import 'dart:math';

import 'package:flutter/material.dart';

import 'theme.dart';

/// The small movements: spring physics and ASCII flourishes. All of them hold
/// still when the system asks for less motion.

/// A damped spring from 0 to 1 with a little overshoot.
class SpringCurve extends Curve {
  const SpringCurve([this.bounce = 9]);

  final double bounce;

  @override
  double transformInternal(double t) => 1 - exp(-6 * t) * cos(bounce * t);
}

bool stillness(BuildContext context) => MediaQuery.disableAnimationsOf(context);

Duration motionTime(BuildContext context, [int milliseconds = 420]) =>
    stillness(context)
    ? Duration.zero
    : Duration(milliseconds: milliseconds);

String formatTime(Duration d) {
  final tenths = d.inMilliseconds ~/ 100;
  final seconds = (tenths ~/ 10) % 60;
  return '${tenths ~/ 600}:${seconds.toString().padLeft(2, '0')}.${tenths % 10}';
}

/// Presses in under the finger and springs back.
class Springy extends StatefulWidget {
  const Springy({super.key, required this.child, this.lift = false});

  final Widget child;

  /// Also rise a little under the pointer.
  final bool lift;

  @override
  State<Springy> createState() => _SpringyState();
}

class _SpringyState extends State<Springy> {
  var _down = false;
  var _over = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _over = true),
      onExit: (_) => setState(() => _over = false),
      child: Listener(
        onPointerDown: (_) => setState(() => _down = true),
        onPointerUp: (_) => setState(() => _down = false),
        onPointerCancel: (_) => setState(() => _down = false),
        child: AnimatedScale(
          scale: _down ? 0.95 : (_over && widget.lift ? 1.04 : 1),
          duration: motionTime(context, _down ? 80 : 420),
          curve: _down ? Curves.easeOut : const SpringCurve(),
          child: widget.child,
        ),
      ),
    );
  }
}

/// A button whose label is embraced by [ brackets ] under the pointer.
class AsciiButton extends StatefulWidget {
  const AsciiButton(
    this.label, {
    super.key,
    required this.onPressed,
    this.primary = false,
    this.glyph,
    this.hint,
    this.height = 40,
    this.focusNode,
  });

  final String label;
  final VoidCallback? onPressed;
  final FocusNode? focusNode;
  final bool primary;

  /// ASCII drawing shown before the label.
  final String? glyph;

  /// Tooltip, usually the keyboard shortcut.
  final String? hint;
  final double height;

  @override
  State<AsciiButton> createState() => _AsciiButtonState();
}

class _AsciiButtonState extends State<AsciiButton> {
  var _over = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null;
    Widget bracket(String char, double from) => ExcludeSemantics(
      child: AnimatedSlide(
        offset: Offset(_over && enabled ? 0 : from, 0),
        duration: motionTime(context),
        curve: const SpringCurve(),
        child: AnimatedOpacity(
          opacity: _over && enabled ? 1 : 0,
          duration: motionTime(context, 140),
          child: Text(char, style: const TextStyle(fontFamily: Tokens.mono)),
        ),
      ),
    );
    final child = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        bracket('[', 1.2),
        const SizedBox(width: 5),
        if (widget.glyph case final glyph?) ...[
          ExcludeSemantics(
            child: Text(
              glyph,
              style: const TextStyle(
                fontFamily: Tokens.mono,
                letterSpacing: 0,
              ),
            ),
          ),
          const SizedBox(width: 7),
        ],
        Flexible(
          child: Text(
            widget.label,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.fade,
          ),
        ),
        const SizedBox(width: 5),
        bracket(']', -1.2),
      ],
    );
    final style = ButtonStyle(
      minimumSize: WidgetStatePropertyAll(Size(36, widget.height)),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 6),
      ),
    );
    void hover(bool value) => setState(() => _over = value);
    final button = widget.primary
        ? FilledButton(
            focusNode: widget.focusNode,
            onPressed: widget.onPressed,
            onHover: hover,
            style: style,
            child: child,
          )
        : OutlinedButton(
            focusNode: widget.focusNode,
            onPressed: widget.onPressed,
            onHover: hover,
            style: style,
            child: child,
          );
    final springy = Springy(child: button);
    return widget.hint == null
        ? springy
        : Tooltip(message: widget.hint!, child: springy);
  }
}

/// Text that arrives as noise and settles into place, left to right.
class ScrambleText extends StatelessWidget {
  const ScrambleText(this.text, {super.key, required this.style});

  final String text;
  final TextStyle style;

  static const _noise = r'#@%&*+=-:.<>/\|';

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: text,
      excludeSemantics: true,
      child: TweenAnimationBuilder<double>(
        // A new key restarts the effect whenever the words change.
        key: ValueKey(text),
        tween: Tween(begin: 0, end: 1),
        duration: motionTime(context, 380),
        builder: (context, t, _) {
          final settled = (text.length * t).floor();
          final shown = t >= 1
              ? text
              : [
                  for (var i = 0; i < text.length; i++)
                    i < settled || text[i] == ' '
                        ? text[i]
                        : _noise[(i * 7 + (t * 23).floor()) % _noise.length],
                ].join();
          return Text(
            shown,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.clip,
            style: style,
          );
        },
      ),
    );
  }
}

/// Progress drawn as `[#####.....] 042%`.
class AsciiBar extends StatelessWidget {
  const AsciiBar(this.progress, {super.key, this.width = 18, this.size = 13});

  final double progress;
  final int width;
  final double size;

  @override
  Widget build(BuildContext context) {
    final full = (progress * width).floor().clamp(0, width);
    final percent = (progress * 100).floor();
    return Semantics(
      label: '$percent percent',
      excludeSemantics: true,
      child: Text(
        '[${'#' * full}${'.' * (width - full)}] '
        '${percent.toString().padLeft(3, '0')}%',
        maxLines: 1,
        softWrap: false,
        style: monoStyle(size: size, color: Tokens.text),
      ),
    );
  }
}

/// The turning stick: | / - \
class AsciiSpinner extends StatefulWidget {
  const AsciiSpinner({super.key, this.size = 14});

  final double size;

  @override
  State<AsciiSpinner> createState() => _AsciiSpinnerState();
}

class _AsciiSpinnerState extends State<AsciiSpinner>
    with SingleTickerProviderStateMixin {
  late final controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 520),
  )..repeat();

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: controller,
    builder: (context, _) => Text(
      r'|/-\'[(controller.value * 4).floor() % 4],
      style: monoStyle(size: widget.size, color: Tokens.text),
    ),
  );
}

/// Drops into place with a bounce when it first appears.
class PopIn extends StatelessWidget {
  const PopIn({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: motionTime(context, 520),
    curve: const SpringCurve(10),
    builder: (context, t, child) => Transform.scale(
      scale: 0.85 + 0.15 * t,
      child: Opacity(opacity: t.clamp(0.0, 1.0), child: child),
    ),
    child: child,
  );
}

/// A choice among a few words, the chosen one filled white.
class ChipRow<T> extends StatelessWidget {
  const ChipRow({
    super.key,
    required this.options,
    required this.selected,
    required this.onSelected,
    this.columns,
  });

  final Map<T, String> options;
  final T selected;
  final ValueChanged<T> onSelected;

  /// Chips per row; all in one row if null.
  final int? columns;

  @override
  Widget build(BuildContext context) {
    final across = columns ?? options.length;
    return LayoutBuilder(
      builder: (context, box) {
        final width = (box.maxWidth - 4 * (across - 1)) / across - 0.01;
        return Wrap(
          spacing: 4,
          runSpacing: 4,
          children: [
            for (final entry in options.entries)
              SizedBox(
                width: width,
                child: Springy(
                  child: Semantics(
                    button: true,
                    selected: entry.key == selected,
                    child: InkWell(
                      onTap: () => onSelected(entry.key),
                      child: AnimatedContainer(
                        duration: motionTime(context, 180),
                        height: 30,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: entry.key == selected
                              ? Tokens.text
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(Tokens.radius),
                          border: Border.all(
                            color: entry.key == selected
                                ? Tokens.text
                                : Tokens.line,
                          ),
                        ),
                        child: Text(
                          entry.value,
                          maxLines: 1,
                          softWrap: false,
                          style: labelStyle(
                            size: 10,
                            spacing: 0.6,
                            color: entry.key == selected
                                ? Tokens.canvas
                                : Tokens.text,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// A labelled slider with its value written beside it.
class LabelledSlider extends StatelessWidget {
  const LabelledSlider({
    super.key,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.text,
    required this.onChanged,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final String text;
  final ValueChanged<double>? onChanged;

  @override
  Widget build(BuildContext context) {
    final top = max > min ? max : min + 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text(label, style: labelStyle()),
            const Spacer(),
            Text(text, style: monoStyle(color: Tokens.text)),
          ],
        ),
        Slider(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          min: min,
          max: top,
          value: value.clamp(min, top),
          label: label,
          semanticFormatterCallback: (_) => '$label $text',
          onChanged: onChanged,
        ),
      ],
    );
  }
}
