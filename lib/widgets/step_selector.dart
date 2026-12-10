import 'package:material_ui/material_ui.dart';

import '../theme/theme_art.dart';
import '../theme/app_palette.dart';
import '../theme/app_theme.dart';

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

  /// Caption above the controls, e.g. "Number of prints".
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

/// The user's hand-drawn bauble (`assets/ui/buttons/bauble.png`) with a
/// white − or + on the ball. Hover grows it a little, pressing shrinks it;
/// disabled = 40 %.
class _StepButton extends StatelessWidget {
  const _StepButton({
    required this.symbol,
    required this.semanticLabel,
    required this.onPressed,
  });

  /// bauble.png is 252×300; the ball (below the cap) is centred 58 % down.
  static const size = Size(84, 100);
  static const ballCentre = Alignment(0, 0.16);

  final String symbol;
  final String semanticLabel;
  final VoidCallback? onPressed;

  static final ButtonStyle _style = ButtonStyle(
    fixedSize: const WidgetStatePropertyAll(size),
    minimumSize: const WidgetStatePropertyAll(size),
    padding: const WidgetStatePropertyAll(EdgeInsets.zero),
    alignment: ballCentre,
    backgroundColor: const WidgetStatePropertyAll(Colors.transparent),
    foregroundColor: WidgetStateProperty.resolveWith(
      (states) => states.contains(WidgetState.disabled)
          ? Colors.white.withValues(alpha: 0.6)
          : Colors.white,
    ),
    textStyle: WidgetStatePropertyAll(AppText.stepperButton),
    overlayColor: const WidgetStatePropertyAll(Colors.transparent),
    splashFactory: NoSplash.splashFactory,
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
                opacity: disabled ? 0.4 : 1,
                child: Image(
                  image: ThemeArt.of(context).stepper,
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) => DecoratedBox(
                    decoration: BoxDecoration(
                      color: AppPalette.of(context).red,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              ),
            ),
            ?child,
          ],
        ),
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: semanticLabel,
      button: true,
      excludeSemantics: true,
      child: TextButton(
        onPressed: onPressed,
        style: _style.copyWith(
          textStyle: WidgetStatePropertyAll(
            AppPalette.of(context).text.stepperButton,
          ),
        ),
        child: Text(symbol),
      ),
    );
  }
}

/// The count on the user's hand-drawn gingerbread house
/// (`assets/ui/buttons/gingerbread.png`), written across the brown wall.
class _ValueBox extends StatelessWidget {
  const _ValueBox({required this.value});

  /// gingerbread.png is 1089×839.
  static const size = Size(169, 130);

  final int value;

  @override
  Widget build(BuildContext context) {
    return SizedBox.fromSize(
      size: size,
      child: Stack(
        children: [
          Positioned.fill(
            child: Image(
              image: ThemeArt.of(context).counter,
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
                child: Text(
                  '$value',
                  style: AppPalette.of(context).text.onGingerbread(48),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
