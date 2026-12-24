import 'package:flutter/material.dart';

/// Design tokens: black, white and hairlines. Colour belongs to the footage.
abstract final class Tokens {
  static const canvas = Color(0xFF000000);
  static const surface = Color(0xFF080808);
  static const raised = Color(0xFF151515);
  static const line = Color(0xFF262626);
  static const lineStrong = Color(0xFF6B6B6B);
  static const text = Color(0xFFF4F4F4);
  static const muted = Color(0xFF9C9C9C);

  static const space1 = 4.0;
  static const space2 = 8.0;
  static const space3 = 12.0;
  static const space4 = 16.0;
  static const space6 = 24.0;
  static const space8 = 32.0;

  static const radius = 3.0;
  static const inspectorWidth = 380.0;
  static const wideBreakpoint = 900.0;
  static const fast = Duration(milliseconds: 180);

  // Fonts that ship with Windows, with fallbacks elsewhere.
  static const display = 'Bahnschrift';
  static const mono = 'Consolas';
  static const body = 'Segoe UI';
  static const monoFallback = ['Menlo', 'Courier New', 'monospace'];
}

/// Uppercase technical label, as on an engineering drawing.
TextStyle labelStyle({
  double size = 11,
  Color color = Tokens.muted,
  double spacing = 1.4,
}) => TextStyle(
  fontFamily: Tokens.display,
  fontSize: size,
  color: color,
  letterSpacing: spacing,
  fontWeight: FontWeight.w400,
);

/// Figures and readouts; Consolas has the slashed zero.
TextStyle monoStyle({double size = 11, Color color = Tokens.muted}) =>
    TextStyle(
      fontFamily: Tokens.mono,
      fontFamilyFallback: Tokens.monoFallback,
      fontSize: size,
      color: color,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

ThemeData buildTheme() {
  const scheme = ColorScheme.dark(
    primary: Tokens.text,
    onPrimary: Tokens.canvas,
    secondary: Tokens.text,
    onSecondary: Tokens.canvas,
    secondaryContainer: Tokens.text,
    onSecondaryContainer: Tokens.canvas,
    surface: Tokens.surface,
    onSurface: Tokens.text,
    onSurfaceVariant: Tokens.muted,
    outline: Tokens.line,
    outlineVariant: Tokens.line,
  );
  final shape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(Tokens.radius),
  );
  const minSize = Size(40, 44);
  final buttonText = labelStyle(size: 13, color: Tokens.text, spacing: 1.6);

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: Tokens.canvas,
    fontFamily: Tokens.body,
    splashFactory: NoSplash.splashFactory,
    focusColor: const Color(0x33FFFFFF),
    hoverColor: const Color(0x14FFFFFF),
    dividerTheme: const DividerThemeData(
      color: Tokens.line,
      thickness: 1,
      space: 1,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: minSize,
        shape: shape,
        textStyle: buttonText,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: minSize,
        shape: shape,
        textStyle: buttonText,
        foregroundColor: Tokens.text,
        side: const BorderSide(color: Tokens.lineStrong),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        shape: shape,
        textStyle: buttonText,
        foregroundColor: Tokens.text,
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        shape: shape,
        textStyle: labelStyle(size: 11, color: Tokens.text, spacing: 0.8),
        foregroundColor: Tokens.text,
        selectedBackgroundColor: Tokens.text,
        selectedForegroundColor: Tokens.canvas,
        side: const BorderSide(color: Tokens.line),
        padding: const EdgeInsets.symmetric(horizontal: 6),
      ),
    ),
    inputDecorationTheme: const InputDecorationThemeData(
      isDense: true,
      enabledBorder: UnderlineInputBorder(
        borderSide: BorderSide(color: Tokens.line),
      ),
      focusedBorder: UnderlineInputBorder(
        borderSide: BorderSide(color: Tokens.text),
      ),
    ),
    switchTheme: SwitchThemeData(
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? Tokens.text : Tokens.canvas,
      ),
      thumbColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? Tokens.canvas : Tokens.muted,
      ),
      trackOutlineColor: const WidgetStatePropertyAll(Tokens.lineStrong),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: Tokens.text,
      linearTrackColor: Tokens.line,
      linearMinHeight: 2,
    ),
    sliderTheme: const SliderThemeData(
      trackHeight: 1,
      activeTrackColor: Tokens.text,
      inactiveTrackColor: Tokens.lineStrong,
      disabledActiveTrackColor: Tokens.lineStrong,
      disabledInactiveTrackColor: Tokens.line,
      overlayColor: Color(0x1FFFFFFF),
      overlayShape: RoundSliderOverlayShape(overlayRadius: 14),
      trackShape: RectangularSliderTrackShape(),
      thumbShape: IsoThumbShape(),
      rangeThumbShape: IsoRangeThumbShape(),
      rangeTrackShape: RectangularRangeSliderTrackShape(),
    ),
  );
}

/// A slider handle shaped like a small isometric plate.
class IsoThumbShape extends SliderComponentShape {
  const IsoThumbShape();

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) => const Size(16, 16);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    _paintPlate(
      context.canvas,
      center,
      enableAnimation.value > 0.5 ? Tokens.text : Tokens.lineStrong,
    );
  }
}

/// The same plate for both ends of a trim slider.
class IsoRangeThumbShape extends RangeSliderThumbShape {
  const IsoRangeThumbShape();

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) => const Size(16, 16);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    bool isDiscrete = false,
    bool isEnabled = false,
    bool? isOnTop,
    TextDirection? textDirection,
    required SliderThemeData sliderTheme,
    Thumb? thumb,
    bool? isPressed,
  }) => _paintPlate(context.canvas, center, Tokens.text);
}

void _paintPlate(Canvas canvas, Offset c, Color color) {
  const half = 8.0, rise = 4.6, depth = 4.0;

  final top = Path()
    ..moveTo(c.dx, c.dy - rise - depth / 2)
    ..lineTo(c.dx + half, c.dy - depth / 2)
    ..lineTo(c.dx, c.dy + rise - depth / 2)
    ..lineTo(c.dx - half, c.dy - depth / 2)
    ..close();
  final sides = Path()
    ..moveTo(c.dx - half, c.dy - depth / 2)
    ..lineTo(c.dx - half, c.dy + depth / 2)
    ..lineTo(c.dx, c.dy + rise + depth / 2)
    ..lineTo(c.dx + half, c.dy + depth / 2)
    ..lineTo(c.dx + half, c.dy - depth / 2)
    ..lineTo(c.dx, c.dy + rise - depth / 2)
    ..close();

  canvas
    ..drawPath(sides, Paint()..color = Tokens.canvas)
    ..drawPath(
      sides,
      Paint()
        ..style = PaintingStyle.stroke
        ..color = color,
    )
    ..drawPath(top, Paint()..color = color);
}
