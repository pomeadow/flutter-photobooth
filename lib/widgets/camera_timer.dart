import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/theme_art.dart';
import '../theme/app_palette.dart';

/// The camera screen's countdown: the seconds written big, cream with a thick
/// dark outline, popping in on every tick; over the theme's timer art
/// ([ThemeArt.timer], e.g. a tree) when it has one.
class CameraTimer extends StatelessWidget {
  const CameraTimer({super.key, required this.seconds, this.height = 160});

  /// Width / height of the trimmed artwork (474×720).
  static const aspectRatio = 474 / 720;

  final int seconds;
  final double height;

  @override
  Widget build(BuildContext context) {
    final art = ThemeArt.of(context).timer;

    final width = height * aspectRatio;
    final palette = AppPalette.of(context);
    return SizedBox(
      width: width,
      height: height,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          if (art != null)
            Positioned.fill(
              child: Image(
                image: ResizeImage.resizeIfNeeded(
                  null,
                  (height * 2).round(),
                  art,
                ),
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
            ),
          TweenAnimationBuilder<double>(
            key: ValueKey(seconds),
            tween: Tween(begin: 1.25, end: 1),
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOutBack,
            builder: (_, scale, child) =>
                Transform.scale(scale: scale, child: child),
            // Wider than the art if a wide font needs it, never clipped.
            child: OverflowBox(
              maxWidth: double.infinity,
              child: Text('$seconds', style: _numberStyle(palette, height)),
            ),
          ),
        ],
      ),
    );
  }

  /// [AppPaletteText.onArt] with an outline as thick as this size needs.
  static TextStyle _numberStyle(AppPalette palette, double height) {
    final style = palette.text.onArt(height * 0.5);
    final outline = style.shadows!.first.color;
    Iterable<Shadow> ring(Color color, double radius) sync* {
      for (var i = 0; i < 16; i++) {
        yield Shadow(
          color: color,
          offset: Offset.fromDirection(i * math.pi / 8, radius),
        );
      }
    }

    return style.copyWith(
      height: 1,
      // The outline, then a little of the text colour over it, so a thin
      // (pack) font still gets thick digits.
      shadows: [
        ...ring(outline, height * 0.04),
        ...ring(style.color!, height * 0.012),
      ],
    );
  }
}
