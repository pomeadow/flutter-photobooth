import 'package:material_ui/material_ui.dart';

import '../widgets/design_canvas.dart';

/// The pictures a theme pack can replace (step 26) — the title background,
/// the title screen's instructions and START, and the button images — plus
/// START's word. Read by widgets with [ThemeArt.of]; [builtIn] is today's
/// look.
///
/// Timer, counter and stepper art must be exactly [sizes] (checked when the
/// pack loads), so the code-drawn number, label and symbols land where the
/// layouts expect them. START and the instructions may be any size: the app
/// only scales them.
@immutable
class ThemeArt {
  const ThemeArt({
    required this.titleBackground,
    this.start,
    this.startLabel = defaultStartLabel,
    required this.timer,
    this.counter,
    this.stepper,
    required this.instructions,
  });

  static const timerAsset = 'assets/ui/buttons/timer_tree.png';

  static const instructionsAsset = 'assets/ui/instructions.png';

  static const defaultStartLabel = 'START';

  static const builtIn = ThemeArt(
    titleBackground: AppBackgrounds.solid,
    timer: AssetImage(timerAsset),
    instructions: AssetImage(instructionsAsset),
  );

  /// Exact pixel size each button image in a pack (`buttons/<name>.png`)
  /// must have: the sizes the widgets' layouts are tuned for.
  static const sizes = {
    'timer': Size(474, 720),
    'counter': Size(1089, 839),
    'stepper': Size(252, 300),
  };

  /// Title screen background.
  final AppBackground titleBackground;

  /// A pack's `buttons/start.png` (any size): the picture replaces the START
  /// ribbon and carries its own word. Null (and in [builtIn]) = the ribbon.
  final ImageProvider? start;

  /// The word on the START ribbon (a pack's `"startLabel"`); also what
  /// screen readers say for a START picture.
  final String startLabel;

  /// Countdown tree; the number circle sits on its lower branches.
  final ImageProvider timer;

  /// Photo counter and the print-count box (a pack's `counter.png`); null =
  /// the plain red/gold badge and the plain value box.
  final ImageProvider? counter;

  /// − / + stepper buttons (a pack's `stepper.png`), the symbol drawn on it; null =
  /// plain red 80×80 buttons.
  final ImageProvider? stepper;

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
      other.start == start &&
      other.startLabel == startLabel &&
      other.timer == timer &&
      other.counter == counter &&
      other.stepper == stepper &&
      other.instructions == instructions;

  @override
  int get hashCode => Object.hash(
    titleBackground,
    start,
    startLabel,
    timer,
    counter,
    stepper,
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
