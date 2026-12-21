import 'package:material_ui/material_ui.dart';

import '../services/sound_service.dart';
import '../theme/app_palette.dart';
import '../theme/theme_art.dart';
import 'icon_motion.dart';
import 'pressable.dart';

/// The title screen's START button, in one of two looks:
///
/// - **Ribbon** (default): a red banner with a gold inset outline and
///   notched tails ([RibbonPainter]), with [label] on it, all in the
///   theme's colours and font. Its tails reach a little past the box
///   (0.3 × [height] on each side, 0.18 × [height] below); leave room.
/// - **Image** ([image], a theme pack's `buttons/start.png`): the picture is
///   the button, scaled to fit [imageSize] and drawn as-is — **the theme's
///   colours and font don't apply**, and no [label] is drawn (the art
///   carries its own word; [label] is what screen readers say). If the
///   picture can't be shown, the ribbon appears instead.
///
/// The ribbon carries the theme's forward icon, if any.
///
/// Either way it handles the button behaviour: tap, hover (grows to 1.03),
/// press (squishes to 0.95; only the ribbon also darkens), and `onPressed:
/// null` = disabled (half opacity, no interaction).
class StartButton extends StatefulWidget {
  const StartButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.image,
    this.width = 760,
    this.height = 140,
  });

  final String label;
  final VoidCallback? onPressed;

  /// Replaces the ribbon (see the class doc); null = the ribbon.
  final ImageProvider? image;
  final double width;
  final double height;

  /// The most a START [image] can take up on the 1920×1080 canvas.
  static const imageSize = Size(800, 240);

  @override
  State<StartButton> createState() => _StartButtonState();
}

class _StartButtonState extends State<StartButton>
    with SingleTickerProviderStateMixin, TapMotion {
  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final art = ThemeArt.of(context);
    final image = widget.image;
    return Pressable(
      label: widget.label,
      onTap: widget.onPressed == null
          ? null
          : () => tapped(
              () => widget.onPressed,
              moves:
                  image == null &&
                  art.forwardIcon != null &&
                  art.forwardMotion != IconMotion.none,
              sound: ButtonSound.start,
            ),
      builder: (context, state) {
        final ribbon = image != null
            ? ConstrainedBox(
                constraints: BoxConstraints.loose(StartButton.imageSize),
                child: Image(
                  key: const Key('start-image'),
                  image: image,
                  fit: BoxFit.contain,
                  filterQuality: FilterQuality.medium,
                  // A picture that can't be shown falls back to the ribbon.
                  errorBuilder: (_, _, _) => _ribbon(palette, state.pressed),
                ),
              )
            : _ribbon(palette, state.pressed);
        return AnimatedScale(
          scale: state.pressed ? 0.95 : (state.hovered ? 1.03 : 1.0),
          duration: const Duration(milliseconds: 120),
          curve: Curves.easeOutBack,
          child: ribbon,
        );
      },
    );
  }

  Widget _ribbon(AppPalette palette, bool pressed) => SizedBox(
    width: widget.width,
    height: widget.height,
    child: CustomPaint(
      painter: RibbonPainter(
        fill: pressed ? palette.redPressed : palette.red,
        outline: palette.gold,
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: widget.height * 0.6,
          vertical: widget.height * 0.12,
        ),
        child: Center(
          child: FittedBox(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (ThemeArt.of(context) case ThemeArt(
                  :final forwardIcon?,
                  :final forwardMotion,
                )) ...[
                  ButtonIcon(
                    image: forwardIcon,
                    motion: forwardMotion,
                    animation: motion,
                  ),
                  const SizedBox(width: 16),
                ],
                Text(widget.label, style: palette.text.decorativeButton),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// A ribbon banner: a rounded band with notched tails tucked behind each
/// end, and a gold outline inset on the band.
class RibbonPainter extends CustomPainter {
  RibbonPainter({required this.fill, required this.outline});

  final Color fill;

  /// The inset outline (gold).
  final Color outline;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final tail = h * 0.75;
    final drop = h * 0.18;
    final tailPaint = Paint()..color = Color.lerp(fill, Colors.black, 0.25)!;

    // Tails: lower than the band, with a V cut in the outer end.
    canvas.drawPath(
      Path()
        ..moveTo(-tail * 0.4, drop)
        ..lineTo(tail, drop)
        ..lineTo(tail, h + drop)
        ..lineTo(-tail * 0.4, h + drop)
        ..lineTo(tail * 0.05, h / 2 + drop)
        ..close(),
      tailPaint,
    );
    canvas.drawPath(
      Path()
        ..moveTo(w + tail * 0.4, drop)
        ..lineTo(w - tail, drop)
        ..lineTo(w - tail, h + drop)
        ..lineTo(w + tail * 0.4, h + drop)
        ..lineTo(w - tail * 0.05, h / 2 + drop)
        ..close(),
      tailPaint,
    );

    final band = RRect.fromRectAndRadius(
      Rect.fromLTWH(tail * 0.5, 0, w - tail, h),
      Radius.circular(h * 0.18),
    );
    canvas.drawRRect(band, Paint()..color = fill);
    canvas.drawRRect(
      band.deflate(h * 0.09),
      Paint()
        ..color = outline
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3,
    );
  }

  @override
  bool shouldRepaint(RibbonPainter old) =>
      old.fill != fill || old.outline != outline;
}
