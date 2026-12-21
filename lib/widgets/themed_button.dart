import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../services/sound_service.dart';
import '../theme/app_palette.dart';
import '../theme/theme_art.dart';
import 'icon_motion.dart';

/// Padding presets from py-photobooth.
enum ThemedButtonSize {
  /// Guest screens: big enough to tap easily (Python: padding 20 × 40).
  regular(EdgeInsets.symmetric(vertical: 36, horizontal: 48)),

  /// Popups: smaller, so they don't outweigh the message.
  compact(EdgeInsets.symmetric(vertical: 16, horizontal: 32), fontSize: 48);

  const ThemedButtonSize(this.padding, {this.fontSize});
  final EdgeInsets padding;

  /// Null = the button text's own size.
  final double? fontSize;
}

/// Regular red/gold button: Back, Next, Print Photo, Start Over, OK.
///
/// Port of `ui/styles.py buttons_css`: red fill, gold text, 3 px gold border,
/// radius 10, hover/pressed shades. Margins are *not* included — the parent
/// layout handles spacing.
///
/// A theme pack can set each type's colours ([AppPalette.forwardButton],
/// [AppPalette.backButton]) and picture ([ThemeArt.forwardButton],
/// [ThemeArt.backButton]).
///
/// Pass `onPressed: null` to disable (dimmed to 50 %).
class ThemedButton extends StatefulWidget {
  const ThemedButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.size = ThemedButtonSize.regular,
    this.back = false,
    this.instant = false,
    this.sound,
  });

  final String label;
  final VoidCallback? onPressed;
  final ThemedButtonSize size;

  /// For the ways back (Back, Start Over): background fill, red text and a
  /// thin gold border, so the solid red buttons stand out as the way forward.
  final bool back;

  /// Act on the tap at once, even if the theme's icon moves (Capture).
  final bool instant;

  /// The tap sound; null = [ButtonSound.back] or [ButtonSound.forward].
  final ButtonSound? sound;

  @override
  State<ThemedButton> createState() => _ThemedButtonState();

  static Color _dim(Color c) => c.withValues(alpha: 0.5);

  /// The button style in palette [p]. Built per palette and cached.
  static ButtonStyle _styleFor(AppPalette p, bool back) =>
      _styles[(p, back)] ??= _build(
        p,
        back ? p.backButton : p.forwardButton,
        back ? 2 : 3,
      );
  static final _styles = <(AppPalette, bool), ButtonStyle>{};

  static ButtonStyle _build(AppPalette p, ButtonColours c, double border) =>
      ButtonStyle(
        backgroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) return _dim(c.fill);
          if (states.contains(WidgetState.pressed)) return c.pressed;
          if (states.contains(WidgetState.hovered)) return c.hover;
          return c.fill;
        }),
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) =>
              states.contains(WidgetState.disabled) ? _dim(c.text) : c.text,
        ),
        side: WidgetStateProperty.resolveWith(
          (states) => BorderSide(
            color: states.contains(WidgetState.disabled)
                ? _dim(c.border)
                : c.border,
            width: border,
          ),
        ),
        shape: const WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(10)),
          ),
        ),
        textStyle: WidgetStatePropertyAll(p.text.button),
        // Qt has no ripple — colour change only.
        overlayColor: const WidgetStatePropertyAll(Colors.transparent),
        splashFactory: NoSplash.splashFactory,
        elevation: const WidgetStatePropertyAll(0),
        mouseCursor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled)
              ? SystemMouseCursors.basic
              : SystemMouseCursors.click,
        ),
      );

  /// [style] with the theme's [picture] instead of the fill and border. Like
  /// the stepper art, it grows on hover and shrinks when pressed.
  static ButtonStyle _withPicture(ButtonStyle style, ImageProvider picture) =>
      style.copyWith(
        backgroundColor: const WidgetStatePropertyAll(Colors.transparent),
        side: const WidgetStatePropertyAll(BorderSide.none),
        backgroundBuilder: (context, states, child) {
          final disabled = states.contains(WidgetState.disabled);
          final scale = disabled
              ? 1.0
              : states.contains(WidgetState.pressed)
              ? 0.92
              : states.contains(WidgetState.hovered)
              ? 1.06
              : 1.0;
          return AnimatedScale(
            scale: scale,
            duration: const Duration(milliseconds: 120),
            curve: Curves.easeOutBack,
            child: Stack(
              fit: StackFit.passthrough,
              children: [
                Positioned.fill(
                  child: Opacity(
                    opacity: disabled ? 0.5 : 1,
                    child: _ButtonPicture(picture),
                  ),
                ),
                ?child,
              ],
            ),
          );
        },
      );
}

class _ThemedButtonState extends State<ThemedButton>
    with SingleTickerProviderStateMixin, TapMotion {
  @override
  Widget build(BuildContext context) {
    final art = ThemeArt.of(context);
    final back = widget.back;
    final picture = back ? art.backButton : art.forwardButton;
    final icon = back ? art.backIcon : art.forwardIcon;
    final iconMotion = back ? art.backMotion : art.forwardMotion;
    var style = ThemedButton._styleFor(AppPalette.of(context), back);
    if (picture != null) style = ThemedButton._withPicture(style, picture);
    return TextButton(
      onPressed: widget.onPressed == null
          ? null
          : () => tapped(
              () => widget.onPressed,
              moves: icon != null && iconMotion != IconMotion.none,
              instant: widget.instant,
              sound:
                  widget.sound ??
                  (widget.back ? ButtonSound.back : ButtonSound.forward),
            ),
      // A picture or a moving icon reaches past the edges; don't cut it.
      clipBehavior: Clip.none,
      style: style.copyWith(
        padding: WidgetStatePropertyAll(widget.size.padding),
        textStyle: WidgetStatePropertyAll(
          AppPalette.of(context).text.button
              .copyWith(fontSize: widget.size.fontSize),
        ),
      ),
      child: icon == null
          ? Text(widget.label)
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Opacity(
                  opacity: widget.onPressed == null ? 0.5 : 1,
                  child: ButtonIcon(
                    image: icon,
                    motion: iconMotion,
                    animation: motion,
                  ),
                ),
                const SizedBox(width: 14),
                Text(widget.label),
              ],
            ),
    );
  }
}

/// A theme's button picture ([ThemeArt.sizes] 480×160) scaled to the
/// button's height: the ends ([ThemeArt.buttonEnd] px) keep their shape and
/// only the middle stretches.
class _ButtonPicture extends StatelessWidget {
  const _ButtonPicture(this.image);

  final ImageProvider image;

  @override
  Widget build(BuildContext context) {
    final size = ThemeArt.sizes['forward']!;
    return LayoutBuilder(
      builder: (context, box) => FittedBox(
        fit: BoxFit.fill,
        // Laid out at the picture's own height, then scaled evenly. Never
        // narrower than the two ends.
        child: SizedBox(
          width: math.max(
            box.maxWidth * size.height / box.maxHeight,
            2 * ThemeArt.buttonEnd + 1,
          ),
          height: size.height,
          child: Image(
            image: image,
            fit: BoxFit.fill,
            centerSlice: Rect.fromLTRB(
              ThemeArt.buttonEnd,
              0,
              size.width - ThemeArt.buttonEnd,
              size.height,
            ),
            filterQuality: FilterQuality.medium,
            gaplessPlayback: true,
            excludeFromSemantics: true,
          ),
        ),
      ),
    );
  }
}
