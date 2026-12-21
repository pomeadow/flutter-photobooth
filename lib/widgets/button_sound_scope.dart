import 'package:material_ui/material_ui.dart';

import '../services/sound_service.dart';

/// Lets buttons play the theme's button sounds ([ButtonSound]) without
/// knowing about the [SoundService]. The app shell puts it above the app;
/// without one (single-widget tests) buttons are silent.
class ButtonSoundScope extends InheritedWidget {
  const ButtonSoundScope({
    super.key,
    required this.onPlay,
    required super.child,
  });

  final void Function(ButtonSound sound) onPlay;

  /// Plays [sound] through the nearest scope, if any. Safe in tap handlers
  /// (it doesn't make [context] depend on the scope).
  static void play(BuildContext context, ButtonSound sound) =>
      context.getInheritedWidgetOfExactType<ButtonSoundScope>()?.onPlay(sound);

  @override
  bool updateShouldNotify(ButtonSoundScope oldWidget) =>
      onPlay != oldWidget.onPlay;
}
