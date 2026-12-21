import 'package:material_ui/material_ui.dart';

/// Whether a [Pressable] is hovered or held down right now.
typedef PressState = ({bool hovered, bool pressed});

/// The button behaviour of a hand-drawn button, so the button only says how
/// it looks: a tap, hover and pressed states for [builder], the pointer
/// cursor, and screen-reader semantics ([label], a button).
///
/// `onTap: null` = disabled: no hover, press or tap, drawn at
/// [disabledOpacity].
///
/// Buttons built on [TextButton] (`ThemedButton`, the stepper) get the same
/// from Flutter's `ButtonStyle` instead.
class Pressable extends StatefulWidget {
  const Pressable({
    super.key,
    required this.label,
    required this.onTap,
    required this.builder,
    this.disabledOpacity = 0.5,
  });

  /// What screen readers say; the child's own text is not read.
  final String label;
  final VoidCallback? onTap;
  final Widget Function(BuildContext context, PressState state) builder;
  final double disabledOpacity;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _hovered = false;
  bool _pressed = false;

  void _set({bool? hovered, bool? pressed}) {
    final h = hovered ?? _hovered;
    final p = pressed ?? _pressed;
    if (h != _hovered || p != _pressed) {
      setState(() {
        _hovered = h;
        _pressed = p;
      });
    }
  }

  @override
  void didUpdateWidget(Pressable old) {
    super.didUpdateWidget(old);
    // Disabled mid-press or mid-hover: don't stay drawn that way.
    if (widget.onTap == null) {
      _hovered = false;
      _pressed = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    final child = widget.builder(context, (
      hovered: _hovered,
      pressed: _pressed,
    ));
    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.label,
      excludeSemantics: true,
      child: enabled
          ? MouseRegion(
              cursor: SystemMouseCursors.click,
              onEnter: (_) => _set(hovered: true),
              onExit: (_) => _set(hovered: false, pressed: false),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (_) => _set(pressed: true),
                onTapUp: (_) => _set(pressed: false),
                onTapCancel: () => _set(pressed: false),
                onTap: widget.onTap,
                child: child,
              ),
            )
          : Opacity(opacity: widget.disabledOpacity, child: child),
    );
  }
}
