import 'package:material_ui/material_ui.dart';

import 'app_theme.dart';
import 'oklch.dart';

/// The colours and font a theme pack can change (step 26), read by widgets
/// at run time with [AppPalette.of]. [christmas] is the built-in "three trees"
/// palette ([AppColors]); a pack's `theme.json` makes another one with
/// [AppPalette.fromBase].
///
/// Only these three colours are themeable. White flash, the disabled fill
/// and the text on counter art stay fixed in [AppColors] / [AppText].
@immutable
class AppPalette {
  const AppPalette({
    required this.red,
    required this.redHover,
    required this.redPressed,
    required this.gold,
    required this.background,
    this.fontFamily,
  });

  /// A palette from its three base colours. Hover and pressed shades move only
  /// OKLCH lightness (+0.06 / −0.07), as the step 24 shades do.
  factory AppPalette.fromBase({
    required Color red,
    required Color gold,
    required Color background,
  }) => AppPalette(
    red: red,
    redHover: shade(red, hoverLightness),
    redPressed: shade(red, pressedLightness),
    gold: gold,
    background: background,
  );

  /// The built-in palette: today's [AppColors].
  static const christmas = AppPalette(
    red: AppColors.red,
    redHover: AppColors.redHover,
    redPressed: AppColors.redPressed,
    gold: AppColors.gold,
    background: AppColors.background,
  );

  static const double hoverLightness = 0.06;
  static const double pressedLightness = -0.07;

  /// [color] with its OKLCH lightness moved by [dl] (hue and chroma kept).
  static Color shade(Color color, double dl) {
    final c = toOklch(color);
    return oklch((c.l + dl).clamp(0.0, 1.0), c.c, c.h);
  }

  /// Buttons, badges, the START ribbon, the timer circle.
  final Color red;
  final Color redHover;
  final Color redPressed;

  /// Text on red, borders, selection outlines, spinners.
  final Color gold;

  /// Screen background.
  final Color background;

  /// Font family for the guest screens: a pack's `font.ttf`, registered
  /// under a unique name when the pack loads. Null = [AppFonts.display].
  final String? fontFamily;

  /// The font family actually used.
  String get font => fontFamily ?? AppFonts.display;

  /// This palette with [family] as its font (null = the built-in font).
  AppPalette withFont(String? family) => AppPalette(
    red: red,
    redHover: redHover,
    redPressed: redPressed,
    gold: gold,
    background: background,
    fontFamily: family,
  );

  /// The palette from the nearest [PaletteScope], or [christmas] if there is
  /// none (widget tests that pump a single widget).
  static AppPalette of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PaletteScope>()?.palette ??
      christmas;

  /// [AppText] styles in this palette's text colour (gold). Built once per
  /// palette (an [Expando], since a const class can't hold a late field).
  AppPaletteText get text => _texts[this] ??= AppPaletteText._(gold, font);
  static final _texts = Expando<AppPaletteText>();

  /// Material theme for the app: background, seed and primary colours.
  ThemeData get theme => _themeData(font);

  /// [theme] in the platform's system font: the admin screen, so a pack
  /// font can never make the settings hard to read.
  ThemeData get systemFontTheme => _themeData(null);

  ThemeData _themeData(String? family) => ThemeData(
    useMaterial3: true,
    scaffoldBackgroundColor: background,
    fontFamily: family,
    fontFamilyFallback: family == null ? null : AppFonts.fallback,
    colorScheme: ColorScheme.fromSeed(
      seedColor: red,
      primary: red,
      secondary: gold,
      surface: background,
    ),
  );

  @override
  bool operator ==(Object other) =>
      other is AppPalette &&
      other.red == red &&
      other.redHover == redHover &&
      other.redPressed == redPressed &&
      other.gold == gold &&
      other.background == background &&
      other.fontFamily == fontFamily;

  @override
  int get hashCode =>
      Object.hash(red, redHover, redPressed, gold, background, fontFamily);

  @override
  String toString() =>
      'AppPalette(red: $red, gold: $gold, '
      'background: $background, font: $font)';
}

/// The [AppText] styles in a palette's font, the gold ones recoloured.
/// Sizes come from [AppText]; the stepper glyphs and the text on art keep
/// their own colours.
class AppPaletteText {
  AppPaletteText._(Color colour, String font)
    : _font = font,
      decorativeButton = _in(AppText.decorativeButton, font, colour),
      button = _in(AppText.button, font, colour),
      counter = _in(AppText.counter, font, colour),
      heading = _in(AppText.heading, font, colour),
      label = _in(AppText.label, font, colour),
      stepperValue = _in(AppText.stepperValue, font, colour),
      stepperButton = _in(AppText.stepperButton, font, null);

  static TextStyle _in(TextStyle style, String font, Color? colour) =>
      style.copyWith(fontFamily: font, color: colour);

  final String _font;

  final TextStyle decorativeButton;
  final TextStyle button;
  final TextStyle counter;
  final TextStyle heading;
  final TextStyle label;
  final TextStyle stepperValue;
  final TextStyle stepperButton;

  /// [AppText.onArt] in this font.
  TextStyle onArt(double fontSize) =>
      AppText.onArt(fontSize).copyWith(fontFamily: _font);
}

/// Provides an [AppPalette] to everything below it. The app shell puts one
/// above `MaterialApp`; switching theme replaces it and every widget that
/// read [AppPalette.of] rebuilds.
///
/// An [InheritedTheme], so dialogs opened below a nested scope (the admin
/// screen's fixed colours) keep that scope's palette.
class PaletteScope extends InheritedTheme {
  const PaletteScope({super.key, required this.palette, required super.child});

  final AppPalette palette;

  @override
  Widget wrap(BuildContext context, Widget child) =>
      PaletteScope(palette: palette, child: child);

  @override
  bool updateShouldNotify(PaletteScope oldWidget) =>
      palette != oldWidget.palette;
}
