import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';

import '../theme/theme_art.dart';
import '../theme/app_palette.dart';

enum BadgeShape {
  /// `counter_css`: radius 20, padding 15.
  rounded,

  /// The photo counter: on the theme's counter art (`ThemeArt.counter`),
  /// "Photos" over "N / 4". Without art (the built-in look), the [rounded]
  /// badge reading "Photos: N / 4" (Python).
  counter,

  /// `timer_css` for numbers: a perfect circle, diameter = max(w, h) of the
  /// padded text.
  circle,

  /// `timer_css` for longer text ("Time's up!"): rounded-end pill.
  pill,
}

/// Gold-on-red label with a 5 px gold border — the camera screen's photo
/// counter and countdown timer.
///
/// Port of py-photobooth `ui/styles.py` `counter_css` / `timer_css`.
class BadgeLabel extends StatelessWidget {
  const BadgeLabel(this.text, {super.key, this.shape = BadgeShape.rounded});

  /// Photo counter, e.g. `BadgeLabel.counter(taken: 1, total: 4)`: "Photos"
  /// over "1 / 4" on the theme's art, or "Photos: 1 / 4" without.
  const BadgeLabel.counter({super.key, required int taken, required int total})
    : text = '$taken / $total',
      shape = BadgeShape.counter;

  /// The counter's size with art (a pack's `counter.png`, 1089×839); the plain
  /// badge is smaller.
  static const counterArtSize = Size(260, 200);

  /// Countdown timer: a circle showing [seconds], or a "Time's up!" pill when
  /// null.
  BadgeLabel.timer({super.key, required int? seconds})
    : text = seconds?.toString() ?? "Time's up!",
      shape = seconds == null ? BadgeShape.pill : BadgeShape.circle;

  final String text;
  final BadgeShape shape;

  EdgeInsets get _padding => switch (shape) {
    BadgeShape.rounded || BadgeShape.counter => const EdgeInsets.all(15),
    BadgeShape.circle => const EdgeInsets.all(10),
    // Extra side padding keeps text clear of the rounded ends.
    BadgeShape.pill => const EdgeInsets.symmetric(vertical: 10, horizontal: 30),
  };

  ShapeBorder _shape(Color gold) {
    final border = BorderSide(color: gold, width: 5);
    return switch (shape) {
      BadgeShape.rounded || BadgeShape.counter => RoundedRectangleBorder(
        side: border,
        borderRadius: BorderRadius.all(Radius.circular(20)),
      ),
      BadgeShape.circle => CircleBorder(side: border),
      BadgeShape.pill => StadiumBorder(side: border),
    };
  }

  Widget _counterArt(AppPalette palette, ImageProvider art) {
    const size = counterArtSize;
    return SizedBox.fromSize(
      size: size,
      child: Stack(
        children: [
          Positioned.fill(
            child: Image(
              image: art,
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) =>
                  DecoratedBox(decoration: BoxDecoration(color: palette.red)),
            ),
          ),
          // The art's text area: inset 10 % at the sides, 27 % from the
          // top and 24 % from the bottom.
          Positioned(
            left: size.width * 0.1,
            right: size.width * 0.1,
            top: size.height * 0.27,
            bottom: size.height * 0.24,
            child: FittedBox(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Photos', style: palette.text.onArt(30)),
                  Text(text, style: palette.text.onArt(52)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final art = ThemeArt.of(context).counter;
    if (shape == BadgeShape.counter && art != null) {
      return _counterArt(palette, art);
    }
    final text = shape == BadgeShape.counter
        ? 'Photos: ${this.text}'
        : this.text;
    final badge = Container(
      padding: _padding,
      decoration: ShapeDecoration(
        color: palette.red,
        shape: _shape(palette.gold),
      ),
      // Factors of 1 → hug the text rather than expanding to fill the parent.
      child: Center(
        widthFactor: 1,
        heightFactor: 1,
        child: Text(
          text,
          style: palette.text.counter,
          textAlign: TextAlign.center,
        ),
      ),
    );

    return shape == BadgeShape.circle ? _Square(child: badge) : badge;
  }
}

/// Lays its child out as a square whose side is the larger of the child's
/// natural width and height. Used to turn a [CircleBorder] badge into a
/// perfect circle regardless of the text's aspect ratio.
class _Square extends SingleChildRenderObjectWidget {
  const _Square({required Widget super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderSquare();
}

class _RenderSquare extends RenderProxyBox {
  Size _squareFor(Size natural, BoxConstraints constraints) {
    final side = math.max(natural.width, natural.height);
    return constraints.constrain(Size.square(side));
  }

  @override
  void performLayout() {
    final child = this.child!;
    child.layout(constraints.loosen(), parentUsesSize: true);
    child.layout(
      BoxConstraints.tight(_squareFor(child.size, constraints)),
      parentUsesSize: true,
    );
    size = child.size;
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      _squareFor(child!.getDryLayout(constraints.loosen()), constraints);
}
