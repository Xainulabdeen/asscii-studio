/// Shades: the darkest-to-brightest areas pick lighter-to-heavier characters.
/// Words: your text repeats in reading order and brightness fades it in and out.
enum TextMode { shades, words }

enum ColorMode { original, tint, mono }

class AsciiSettings {
  const AsciiSettings({
    this.columns = 120,
    this.characters = ' .:-=+*#%@',
    this.textMode = TextMode.shades,
    this.colorMode = ColorMode.original,
    this.tint = 0xFF4ADE80,
    this.background = 0xFF000000,
    this.contrast = 1.2,
    this.invert = false,
  });

  static const minColumns = 40;
  static const maxColumns = 240;

  /// Characters across the frame. More columns means more detail.
  final int columns;
  final String characters;
  final TextMode textMode;
  final ColorMode colorMode;

  /// ARGB colour used when [colorMode] is [ColorMode.tint].
  final int tint;
  final int background;
  final double contrast;
  final bool invert;

  AsciiSettings copyWith({
    int? columns,
    String? characters,
    TextMode? textMode,
    ColorMode? colorMode,
    int? tint,
    int? background,
    double? contrast,
    bool? invert,
  }) {
    return AsciiSettings(
      columns: columns ?? this.columns,
      characters: characters ?? this.characters,
      textMode: textMode ?? this.textMode,
      colorMode: colorMode ?? this.colorMode,
      tint: tint ?? this.tint,
      background: background ?? this.background,
      contrast: contrast ?? this.contrast,
      invert: invert ?? this.invert,
    );
  }
}
