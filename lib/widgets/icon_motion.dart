import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../services/sound_service.dart';
import 'button_sound_scope.dart';

/// How a theme's button icon moves when tapped (`"iconAnimation"` in
/// `theme.json`).
enum IconMotion {
  /// Stays still.
  none,

  /// Rocks from its top centre and settles: a bell, a bauble.
  swing,

  /// One full turn: a snowflake, a star.
  spin,

  /// Hops up twice, lower the second time: a present.
  bounce,

  /// Grows and shrinks back: anything.
  pulse;

  /// The motion called [name], or null.
  static IconMotion? byName(String name) =>
      values.where((m) => m.name == name.trim().toLowerCase()).firstOrNull;
}

/// [child] moved by [motion] as [animation] runs from 0 to 1. At both ends
/// it is exactly in place.
class MovingIcon extends StatelessWidget {
  const MovingIcon({
    super.key,
    required this.motion,
    required this.animation,
    required this.child,
  });

  final IconMotion motion;
  final Animation<double> animation;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: animation,
    child: child,
    builder: (context, child) {
      final t = animation.value;
      return switch (motion) {
        IconMotion.none => child!,
        IconMotion.swing => Transform.rotate(
          alignment: Alignment.topCenter,
          angle: math.pi / 9 * math.sin(4 * math.pi * t) * (1 - t),
          child: child,
        ),
        IconMotion.spin => Transform.rotate(
          angle: 2 * math.pi * Curves.easeInOut.transform(t),
          child: child,
        ),
        IconMotion.bounce => FractionalTranslation(
          translation: Offset(
            0,
            -0.3 * math.sin(2 * math.pi * t).abs() * (1 - t),
          ),
          child: child,
        ),
        IconMotion.pulse => Transform.scale(
          scale: 1 + 0.25 * math.sin(math.pi * t),
          child: child,
        ),
      };
    },
  );
}

/// Plays an icon's motion on tap, then does the tap's action.
mixin TapMotion<T extends StatefulWidget>
    on State<T>, SingleTickerProviderStateMixin<T> {
  static const duration = Duration(milliseconds: 600);

  /// How long the action waits, so the motion is seen before the screen
  /// changes.
  static const wait = Duration(milliseconds: 400);

  late final AnimationController motion;
  Timer? _waiting;

  @override
  void initState() {
    super.initState();
    motion = AnimationController(vsync: this, duration: duration);
  }

  @override
  void dispose() {
    _waiting?.cancel();
    motion.dispose();
    super.dispose();
  }

  /// A tap. [moves] false = just do [action]. [instant] = don't wait for the
  /// motion. Taps while waiting are ignored. [action] is read when it's due,
  /// so a button disabled meanwhile does nothing. [sound] plays at once
  /// (the theme's button sound, if it has one).
  void tapped(
    VoidCallback? Function() action, {
    required bool moves,
    bool instant = false,
    ButtonSound? sound,
  }) {
    if (_waiting != null) return;
    if (sound != null) ButtonSoundScope.play(context, sound);
    if (moves) motion.forward(from: 0);
    if (!moves || instant) {
      action()?.call();
      return;
    }
    _waiting = Timer(wait, () {
      _waiting = null;
      // A popup opened or closed meanwhile: this button is no longer in use.
      if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? true)) return;
      action()?.call();
    });
  }
}

/// A theme's button icon (any size, trimmed) next to a label.
class ButtonIcon extends StatelessWidget {
  const ButtonIcon({
    super.key,
    required this.image,
    required this.motion,
    required this.animation,
  });

  static const maxSize = Size(90, 48);

  final ImageProvider image;
  final IconMotion motion;
  final Animation<double> animation;

  @override
  Widget build(BuildContext context) => MovingIcon(
    motion: motion,
    animation: animation,
    child: ConstrainedBox(
      constraints: BoxConstraints.loose(maxSize),
      child: Image(
        image: image,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.medium,
        excludeFromSemantics: true,
        errorBuilder: (_, _, _) => const SizedBox.shrink(),
      ),
    ),
  );
}
