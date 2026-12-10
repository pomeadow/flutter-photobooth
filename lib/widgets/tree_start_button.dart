import 'package:material_ui/material_ui.dart';

import '../theme/theme_art.dart';
import '../theme/app_palette.dart';

/// The title screen's START: the user's three-pine artwork
/// (`assets/ui/buttons/start_trees.png`) with a red ribbon banner across the
/// trunks carrying the label. The banner is drawn in code until the artwork
/// has its own.
///
/// Hover lifts it slightly, pressing squishes it. Pass `onPressed: null` to
/// disable (half opacity, no interaction).
class TreeStartButton extends StatefulWidget {
  const TreeStartButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.width = 760,
  });

  /// Width / height of the trimmed artwork (1600×796).
  static const aspectRatio = 1600 / 796;

  final String label;
  final VoidCallback? onPressed;
  final double width;

  @override
  State<TreeStartButton> createState() => _TreeStartButtonState();
}

class _TreeStartButtonState extends State<TreeStartButton> {
  bool _hovered = false;
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed != value) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final height = widget.width / TreeStartButton.aspectRatio;
    final enabled = widget.onPressed != null;
    final scale = _pressed ? 0.95 : (_hovered ? 1.03 : 1.0);
    final palette = AppPalette.of(context);

    final art = SizedBox(
      width: widget.width,
      height: height,
      child: Stack(
        children: [
          Positioned.fill(
            child: Image(
              // Decoded near its on-screen size (the file is 2×).
              image: ResizeImage.resizeIfNeeded(
                (widget.width * 2).round(),
                null,
                ThemeArt.of(context).start,
              ),
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
          ),
          // Across the trunks, between the lowest branches and the snow.
          Positioned(
            left: widget.width * 0.08,
            right: widget.width * 0.08,
            top: height * 0.7,
            height: height * 0.25,
            child: CustomPaint(
              painter: RibbonPainter(
                fill: _pressed ? palette.redPressed : palette.red,
                outline: palette.gold,
              ),
              child: Center(
                child: FittedBox(
                  child: Text(
                    widget.label,
                    style: palette.text.decorativeButton,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );

    if (!enabled) return Opacity(opacity: 0.5, child: art);

    return Semantics(
      button: true,
      label: widget.label,
      excludeSemantics: true,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() {
          _hovered = false;
          _pressed = false;
        }),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => _setPressed(true),
          onTapUp: (_) => _setPressed(false),
          onTapCancel: () => _setPressed(false),
          onTap: widget.onPressed,
          child: AnimatedScale(
            scale: scale,
            duration: const Duration(milliseconds: 120),
            curve: Curves.easeOutBack,
            child: art,
          ),
        ),
      ),
    );
  }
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
