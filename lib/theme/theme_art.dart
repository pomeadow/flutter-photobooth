import 'package:material_ui/material_ui.dart';

import '../widgets/design_canvas.dart';
import '../widgets/icon_motion.dart';

/// The pictures a theme pack can replace (step 26) — the title background,
/// the title screen's instructions and START, and the button images — plus
/// START's word and the stepper's caption. Read by widgets with [ThemeArt.of]; [builtIn] is today's
/// look.
///
/// Timer, counter, stepper and forward / back button art must be exactly [sizes] (checked when the
/// pack loads), so the code-drawn number, label and symbols land where the
/// layouts expect them. START and the instructions may be any size: the app
/// only scales them.
@immutable
class ThemeArt {
  const ThemeArt({
    this.titleBackground,
    this.screensBackground,
    this.start,
    this.startLabel = defaultStartLabel,
    this.stepperLabel = defaultStepperLabel,
    this.timer,
    this.counter,
    this.stepper,
    this.forwardButton,
    this.backButton,
    this.forwardIcon,
    this.backIcon,
    this.forwardMotion = IconMotion.pulse,
    this.backMotion = IconMotion.pulse,
    this.stepperMotion = IconMotion.none,
    required this.instructions,
  });

  static const instructionsAsset = 'assets/ui/instructions.png';

  static const defaultStartLabel = 'START';

  static const defaultStepperLabel = 'Number of prints (1 print = 2 strips)';

  static const builtIn = ThemeArt(instructions: AssetImage(instructionsAsset));

  /// Exact pixel size each button image in a pack (`buttons/<name>.png`)
  /// must have: the sizes the widgets' layouts are tuned for.
  static const sizes = {
    'timer': Size(474, 720),
    'counter': Size(1089, 839),
    'stepper': Size(252, 300),
    'forward': Size(480, 160),
    'back': Size(480, 160),
  };

  /// The part at each end of a forward / back button picture that keeps its
  /// shape; only the middle stretches to the button's width.
  static const buttonEnd = 100.0;

  /// Title screen background (a pack's `background.png`); null = plain, the
  /// built-in look since 2026-12-21.
  final AppBackground? titleBackground;

  /// Behind the look, template, print and share screens (a pack's
  /// `background_screens.png`); null = plain. Not on the camera screen, which
  /// the live picture fills.
  final AppBackground? screensBackground;

  /// A pack's `buttons/start.png` (any size): the picture replaces the START
  /// ribbon and carries its own word. Null (and in [builtIn]) = the ribbon.
  final ImageProvider? start;

  /// The word on the START ribbon (a pack's `"startLabel"`); also what
  /// screen readers say for a START picture.
  final String startLabel;

  /// The caption over the print-count stepper (a pack's `"stepperLabel"`);
  /// empty = no caption.
  final String stepperLabel;

  /// Null (and in [builtIn]) = the plain red/gold circle.
  final ImageProvider? timer;

  /// Photo counter and the print-count box (a pack's `counter.png`); null =
  /// the plain red/gold badge and the plain value box.
  final ImageProvider? counter;

  /// − / + stepper buttons (a pack's `stepper.png`), the symbol drawn on it; null =
  /// plain red 80×80 buttons.
  final ImageProvider? stepper;

  /// Backgrounds of the regular buttons (a pack's `forward.png`, `back.png`),
  /// the label written on them; null = the palette's fill and border.
  final ImageProvider? forwardButton;
  final ImageProvider? backButton;

  /// Small pictures beside the label (a pack's `forward_icon.png`,
  /// `back_icon.png`, any size) and how they move on tap. The forward icon
  /// is on the START ribbon too.
  final ImageProvider? forwardIcon;
  final ImageProvider? backIcon;
  final IconMotion forwardMotion;
  final IconMotion backMotion;

  /// How the − / + art moves on tap.
  final IconMotion stepperMotion;

  /// "How it works" picture above START on the title screen (any size;
  /// contain-fitted).
  final ImageProvider instructions;

  /// The art from the nearest [ThemeArtScope], or [builtIn].
  static ThemeArt of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ThemeArtScope>()?.art ??
      builtIn;

  @override
  bool operator ==(Object other) =>
      other is ThemeArt &&
      other.titleBackground == titleBackground &&
      other.screensBackground == screensBackground &&
      other.start == start &&
      other.startLabel == startLabel &&
      other.stepperLabel == stepperLabel &&
      other.timer == timer &&
      other.counter == counter &&
      other.stepper == stepper &&
      other.forwardButton == forwardButton &&
      other.backButton == backButton &&
      other.forwardIcon == forwardIcon &&
      other.backIcon == backIcon &&
      other.forwardMotion == forwardMotion &&
      other.backMotion == backMotion &&
      other.stepperMotion == stepperMotion &&
      other.instructions == instructions;

  @override
  int get hashCode => Object.hash(
    titleBackground,
    screensBackground,
    start,
    startLabel,
    stepperLabel,
    timer,
    counter,
    stepper,
    forwardButton,
    backButton,
    forwardIcon,
    backIcon,
    forwardMotion,
    backMotion,
    stepperMotion,
    instructions,
  );
}

/// Provides [ThemeArt] below it; the app shell puts one next to the
/// `PaletteScope`.
class ThemeArtScope extends InheritedWidget {
  const ThemeArtScope({super.key, required this.art, required super.child});

  final ThemeArt art;

  @override
  bool updateShouldNotify(ThemeArtScope oldWidget) => art != oldWidget.art;
}
