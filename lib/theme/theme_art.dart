import 'package:material_ui/material_ui.dart';

import '../widgets/design_canvas.dart';

/// The pictures a theme pack can replace (step 26): the title background and
/// the four hand-drawn button images. Read by widgets with [ThemeArt.of];
/// [builtIn] is today's artwork.
///
/// Button art from a pack must be exactly [sizes] (checked when the pack
/// loads), so the code-drawn label, number and symbols land where they do on
/// the built-in drawings.
@immutable
class ThemeArt {
  const ThemeArt({
    required this.titleBackground,
    required this.start,
    required this.timer,
    required this.counter,
    required this.stepper,
  });

  static const startAsset = 'assets/ui/buttons/start_trees.png';
  static const timerAsset = 'assets/ui/buttons/timer_tree.png';
  static const counterAsset = 'assets/ui/buttons/gingerbread.png';
  static const stepperAsset = 'assets/ui/buttons/bauble.png';

  static const builtIn = ThemeArt(
    titleBackground: AppBackgrounds.solid,
    start: AssetImage(startAsset),
    timer: AssetImage(timerAsset),
    counter: AssetImage(counterAsset),
    stepper: AssetImage(stepperAsset),
  );

  /// Exact pixel size of each button image in a pack (`buttons/<name>.png`),
  /// = the built-in drawings' size.
  static const sizes = {
    'start': Size(1600, 796),
    'timer': Size(474, 720),
    'counter': Size(1089, 839),
    'stepper': Size(252, 300),
  };

  /// Title screen background.
  final AppBackground titleBackground;

  /// START button (three trees); the red ribbon and label are drawn on it.
  final ImageProvider start;

  /// Countdown tree; the number circle sits on its lower branches.
  final ImageProvider timer;

  /// Photo counter and the print-count box (gingerbread house).
  final ImageProvider counter;

  /// − / + stepper buttons (bauble); the symbol sits on the ball.
  final ImageProvider stepper;

  /// The art from the nearest [ThemeArtScope], or [builtIn].
  static ThemeArt of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ThemeArtScope>()?.art ??
      builtIn;

  @override
  bool operator ==(Object other) =>
      other is ThemeArt &&
      other.titleBackground == titleBackground &&
      other.start == start &&
      other.timer == timer &&
      other.counter == counter &&
      other.stepper == stepper;

  @override
  int get hashCode =>
      Object.hash(titleBackground, start, timer, counter, stepper);
}

/// Provides [ThemeArt] below it; the app shell puts one next to the
/// `PaletteScope`.
class ThemeArtScope extends InheritedWidget {
  const ThemeArtScope({super.key, required this.art, required super.child});

  final ThemeArt art;

  @override
  bool updateShouldNotify(ThemeArtScope oldWidget) => art != oldWidget.art;
}
