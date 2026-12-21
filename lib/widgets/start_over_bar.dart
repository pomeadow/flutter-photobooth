import 'package:material_ui/material_ui.dart';

import 'themed_button.dart';
import 'themed_dialog.dart';

/// A screen's bottom row ([child]) with "Start Over" at its left
/// edge, vertically centred with it: the same place on the Look, selection
/// and print screens, far from Next / Print so it isn't hit by mistake. It
/// asks before calling [onStartOver].
///
/// [child] must fill the width and keep [reservedWidth] clear on the left.
class StartOverBar extends StatefulWidget {
  const StartOverBar({
    super.key,
    required this.onStartOver,
    required this.child,
  });

  /// The button never gets wider than this; it shrinks if a wide (pack)
  /// font needs more, so it can't cover the look tiles.
  static const maxButtonWidth = 335.0;

  /// [maxButtonWidth] plus a small gap.
  static const reservedWidth = 345.0;

  static const question = 'Start over?';
  static const warning = "You'll lose your photos and choices.";

  /// After the guest confirmed. Null = the button is disabled.
  final VoidCallback? onStartOver;
  final Widget child;

  @override
  State<StartOverBar> createState() => _StartOverBarState();
}

class _StartOverBarState extends State<StartOverBar> {
  Future<void> _ask() async {
    final confirmed = await showThemedDialog<bool>(
      context,
      title: StartOverBar.question,
      text: StartOverBar.warning,
      buttons: (context) => [
        ThemedButton(
          key: const Key('confirm-start-over'),
          label: 'Start Over',
          back: true,
          size: ThemedButtonSize.compact,
          onPressed: () => Navigator.of(context).pop(true),
        ),
        ThemedButton(
          label: 'Keep going',
          size: ThemedButtonSize.compact,
          onPressed: () => Navigator.of(context).pop(false),
        ),
      ],
    );
    if (mounted && confirmed == true) widget.onStartOver?.call();
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.passthrough,
    children: [
      widget.child,
      Positioned.fill(
        child: Align(
          alignment: Alignment.centerLeft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: StartOverBar.maxButtonWidth,
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: ThemedButton(
                label: 'Start Over',
                back: true,
                onPressed: widget.onStartOver == null ? null : _ask,
              ),
            ),
          ),
        ),
      ),
    ],
  );
}
