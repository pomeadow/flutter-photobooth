import 'package:material_ui/material_ui.dart';

import '../services/sound_service.dart';
import '../theme/theme_art.dart';
import '../theme/app_palette.dart';
import '../theme/app_theme.dart';
import 'icon_motion.dart';

/// "− [value] +" stepper with an optional caption above — "Number of prints".
///
/// Port of py-photobooth `components/range_selector.py`, as a *controlled*
/// widget: the parent owns [value] and updates it from [onChanged], so it can
/// be reset per session.
///
/// Values are clamped to [min]..[max] (Python could overshoot by a step).
/// The − / + button is disabled at the respective limit. [max] null = no limit.
class StepSelector extends StatelessWidget {
  const StepSelector({
    super.key,
    required this.value,
    required this.onChanged,
    this.min = 1,
    this.max,
    this.step = 2,
    this.label,
  }) : assert(step > 0),
       assert(max == null || max >= min);

  final int value;
  final ValueChanged<int> onChanged;
  final int min;
  final int? max;
  final int step;

  /// Caption above the controls, e.g. "Number of prints (1 print = 2 strips)".
  final String? label;

  bool get _canDecrement => value > min;
  bool get _canIncrement => max == null || value < max!;

  int _clamp(int v) {
    if (v < min) return min;
    if (max != null && v > max!) return max!;
    return v;
  }

  @override
  Widget build(BuildContext context) {
    final controls = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _StepButton(
          symbol: '−',
          semanticLabel: 'Decrease',
          onPressed: _canDecrement
              ? () => onChanged(_clamp(value - step))
              : null,
        ),
        const SizedBox(width: 20),
        _ValueBox(value: value),
        const SizedBox(width: 20),
        _StepButton(
          symbol: '+',
          semanticLabel: 'Increase',
          onPressed: _canIncrement
              ? () => onChanged(_clamp(value + step))
              : null,
        ),
      ],
    );

    return Padding(
      padding: const EdgeInsets.all(10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (label != null)
            Padding(
              padding: const EdgeInsets.all(10),
              child: Text(label!, style: AppPalette.of(context).text.label),
            ),
          controls,
        ],
      ),
    );
  }
}

/// A − or + button: the theme's stepper art (`ThemeArt.stepper`) with a
/// white symbol on it, or, without art (the built-in
/// look), a plain 100×100 red button (radius 10). Hover grows it a
/// little, pressing shrinks it; disabled = 40 %.
class _StepButton extends StatefulWidget {
  const _StepButton({
    required this.symbol,
    required this.semanticLabel,
    required this.onPressed,
  });

  /// With art: a pack's `stepper.png` is 252×300, and the symbol sits
  /// centred 58 % down ([symbolCentre]), below a hook or cap at the top.
  static const artSize = Size(84, 100);
  static const symbolCentre = Alignment(0, 0.16);

  /// Without art (Python's `range_selector.py`).
  static const plainSize = Size(100, 100);

  final String symbol;
  final String semanticLabel;
  final VoidCallback? onPressed;

  @override
  State<_StepButton> createState() => _StepButtonState();

  /// With art, tapping also plays [motion] (the theme's stepper
  /// `"iconAnimation"`).
  static ButtonStyle _style(
    ImageProvider? art,
    AppPalette palette,
    IconMotion motion,
    Animation<double> animation,
  ) {
    final size = art == null ? plainSize : artSize;
    return ButtonStyle(
      fixedSize: WidgetStatePropertyAll(size),
      minimumSize: WidgetStatePropertyAll(size),
      padding: const WidgetStatePropertyAll(EdgeInsets.zero),
      alignment: art == null ? Alignment.center : symbolCentre,
      backgroundColor: const WidgetStatePropertyAll(Colors.transparent),
      foregroundColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.disabled)
            ? Colors.white.withValues(alpha: 0.6)
            : Colors.white,
      ),
      textStyle: WidgetStatePropertyAll(palette.text.stepperButton),
      overlayColor: const WidgetStatePropertyAll(Colors.transparent),
      splashFactory: NoSplash.splashFactory,
      backgroundBuilder: (context, states, child) {
        final disabled = states.contains(WidgetState.disabled);
        final pressed = states.contains(WidgetState.pressed);
        final hovered = states.contains(WidgetState.hovered);
        final scale = disabled
            ? 1.0
            : pressed
            ? 0.92
            : hovered
            ? 1.06
            : 1.0;
        final Widget face = art == null
            ? DecoratedBox(
                decoration: BoxDecoration(
                  color: disabled
                      ? AppColors.disabledFill
                      : pressed
                      ? palette.redPressed
                      : hovered
                      ? palette.redHover
                      : palette.red,
                  borderRadius: BorderRadius.circular(10),
                ),
              )
            : Image(
                image: art,
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) => DecoratedBox(
                  decoration: BoxDecoration(
                    color: palette.red,
                    shape: BoxShape.circle,
                  ),
                ),
              );
        return MovingIcon(
          motion: art == null ? IconMotion.none : motion,
          animation: animation,
          child: AnimatedScale(
            scale: scale,
            duration: const Duration(milliseconds: 120),
            curve: Curves.easeOutBack,
            child: Stack(
              fit: StackFit.passthrough,
              children: [
                Positioned.fill(
                  child: Opacity(opacity: disabled ? 0.4 : 1, child: face),
                ),
                ?child,
              ],
            ),
          ),
        );
      },
    );
  }
}

class _StepButtonState extends State<_StepButton>
    with SingleTickerProviderStateMixin, TapMotion {
  @override
  Widget build(BuildContext context) {
    final art = ThemeArt.of(context);
    return Semantics(
      label: widget.semanticLabel,
      button: true,
      excludeSemantics: true,
      child: TextButton(
        onPressed: widget.onPressed == null
            ? null
            : () => tapped(
                () => widget.onPressed,
                moves:
                    art.stepper != null && art.stepperMotion != IconMotion.none,
                instant: true,
                sound: ButtonSound.stepper,
              ),
        // A backgroundBuilder makes buttons clip by default, which cut the
        // art off when it grows on hover.
        clipBehavior: Clip.none,
        style: _StepButton._style(
          art.stepper,
          AppPalette.of(context),
          art.stepperMotion,
          motion,
        ),
        child: Text(widget.symbol),
      ),
    );
  }
}

/// The count: written across the theme's counter art (`ThemeArt.counter`);
/// without art (the built-in
/// look), a 140×100 box (light fill, 2 px red border, gold 36 px).
class _ValueBox extends StatelessWidget {
  const _ValueBox({required this.value});

  /// With art: a pack's `counter.png` is 1089×839.
  static const artSize = Size(169, 130);
  static const plainSize = Size(140, 100);

  final int value;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final art = ThemeArt.of(context).counter;
    if (art == null) {
      return Container(
        width: plainSize.width,
        height: plainSize.height,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: const Color(0xFFF5F5F5),
          border: Border.all(color: palette.red, width: 2),
        ),
        child: FittedBox(
          child: Text('$value', style: palette.text.stepperValue),
        ),
      );
    }
    const size = artSize;
    return SizedBox.fromSize(
      size: size,
      child: Stack(
        children: [
          Positioned.fill(
            child: Image(
              image: art,
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) => const DecoratedBox(
                decoration: BoxDecoration(color: AppColors.disabledFill),
              ),
            ),
          ),
          // The wall between the roof and the snow.
          Positioned(
            left: size.width * 0.1,
            right: size.width * 0.1,
            top: size.height * 0.3,
            bottom: size.height * 0.26,
            child: Center(
              child: FittedBox(
                child: Text('$value', style: palette.text.onArt(48)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
