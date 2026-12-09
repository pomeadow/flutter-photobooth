import 'package:material_ui/material_ui.dart';

/// Single source of truth for fonts. Widgets must never hard-code a font name.
///
/// To switch font: change [display] (and register the .ttf in pubspec.yaml if
/// it isn't a system font), then do a full restart.
class AppFonts {
  AppFonts._();

  /// Buttons, counters, timer, headings. Bundled (`assets/fonts/`), so it
  /// looks the same on macOS, Windows and iPad. Was the system font Impact.
  static const String display = 'DynaPuff';

  /// Used when [display] is missing on the device.
  static const List<String> fallback = [];
}

/// The "three trees" palette: red, gold and pine green, chosen in OKLCH
/// (`oklch(L C h)`, as in CSS). The values stay `const` hex so widgets can
/// use them in const constructors; `test/theme/app_theme_test.dart` checks
/// each one against its OKLCH source with [oklch] (`lib/theme/oklch.dart`).
/// Hover and pressed shades move only lightness (L ±), keeping the hue.
class AppColors {
  AppColors._();

  /// Red — buttons and badges. oklch(0.48 0.15 22).
  static const Color red = Color(0xFFA12F35);

  /// oklch(0.54 0.15 22): red, lighter.
  static const Color redHover = Color(0xFFB54245);

  /// oklch(0.41 0.15 22): red, darker.
  static const Color redPressed = Color(0xFF8A1522);

  /// DecorativeButton states; same as the regular buttons now.
  static const Color decorativeHover = redHover;
  static const Color decorativePressed = redPressed;

  /// Gold — text on red, borders, selection outlines. oklch(0.8 0.11 85).
  static const Color gold = Color(0xFFDEB866);

  /// Pine green, from the tree artwork. oklch(0.42 0.1 155).
  static const Color pine = Color(0xFF095C34);

  /// Warm white screen background. oklch(0.985 0.008 80).
  static const Color background = Color(0xFFFDFAF4);
  static const Color disabledFill = Color(0xFFF5F5F5);
  static const Color flash = Color(0xFFFFFFFF);
}

/// Text styles. Sizes are in design-canvas pixels (1920×1080, see step 2).
class AppText {
  AppText._();

  static const TextStyle _display = TextStyle(
    fontFamily: AppFonts.display,
    fontFamilyFallback: AppFonts.fallback,
    fontWeight: FontWeight.bold,
    // DynaPuff is a variable font: the weight axis must be set explicitly.
    fontVariations: [FontVariation('wght', 700)],
    color: AppColors.gold,
    // Explicit, so text never gets Flutter's yellow "no Material" underline.
    decoration: TextDecoration.none,
  );

  /// START button label — 60 bold.
  static final TextStyle decorativeButton = _display.copyWith(fontSize: 60);

  /// Regular themed buttons (Back / Next / Print / Start over).
  static final TextStyle button = _display.copyWith(fontSize: 32);

  /// "Photos: N / 4" counter and countdown timer — 64 bold.
  static final TextStyle counter = _display.copyWith(fontSize: 64);

  /// "Preview" heading on the selection screen.
  static final TextStyle heading = _display.copyWith(fontSize: 24);

  /// Stepper caption, e.g. "Number of prints" (Qt 18pt ≈ 24px).
  static final TextStyle label = _display.copyWith(fontSize: 24);

  /// Stepper value box.
  static final TextStyle stepperValue = _display.copyWith(fontSize: 36);

  /// Stepper −/+ glyphs.
  static final TextStyle stepperButton = _display.copyWith(
    fontSize: 32,
    color: Colors.white,
  );

  /// Text written on the gingerbread house (photo counter, print count):
  /// cream with a dark brown outline, so it reads over the windows and icing.
  static TextStyle onGingerbread(double fontSize) => _display.copyWith(
    fontSize: fontSize,
    color: const Color(0xFFFFF6E5),
    shadows: [
      for (final (dx, dy) in const [(-2, -2), (2, -2), (-2, 2), (2, 2)])
        Shadow(
          color: const Color(0xFF4A2511),
          offset: Offset(dx * 1.0, dy * 1.0),
        ),
      const Shadow(color: Color(0x99000000), blurRadius: 6),
    ],
  );
}

class AppTheme {
  AppTheme._();

  static ThemeData get light => ThemeData(
    useMaterial3: true,
    scaffoldBackgroundColor: AppColors.background,
    fontFamily: AppFonts.display,
    fontFamilyFallback: AppFonts.fallback,
    colorScheme: ColorScheme.fromSeed(
      seedColor: AppColors.red,
      primary: AppColors.red,
      secondary: AppColors.gold,
      surface: AppColors.background,
    ),
  );
}
