import 'package:material_ui/material_ui.dart';

import '../theme/theme_art.dart';
import '../theme/app_palette.dart';

/// The camera screen's photo counter: on the theme's counter art
/// ([ThemeArt.counter]), "Photos" over "N / 4"; without art (the built-in
/// look), a gold-on-red rounded badge with a 5 px gold border reading
/// "Photos: N / 4" (py-photobooth `counter_css`).
class BadgeLabel extends StatelessWidget {
  /// e.g. `BadgeLabel.counter(taken: 1, total: 4)`.
  const BadgeLabel.counter({super.key, required int taken, required int total})
    : text = '$taken / $total';

  /// The counter's size with art (a pack's `counter.png`, 1089×839); the plain
  /// badge is smaller.
  static const counterArtSize = Size(260, 200);

  /// The plain counter's height; the camera screen's buttons match it.
  static const counterHeight = 132.0;

  final String text;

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
    if (art != null) return _counterArt(palette, art);
    return Container(
      height: counterHeight,
      padding: const EdgeInsets.all(15),
      decoration: ShapeDecoration(
        color: palette.red,
        shape: RoundedRectangleBorder(
          side: BorderSide(color: palette.gold, width: 5),
          borderRadius: const BorderRadius.all(Radius.circular(20)),
        ),
      ),
      // Factors of 1 → hug the text rather than expanding to fill the parent.
      child: Center(
        widthFactor: 1,
        heightFactor: 1,
        child: Text(
          'Photos: $text',
          style: palette.text.counter,
          textAlign: TextAlign.center,
        ),
      ),
    );
  }
}
