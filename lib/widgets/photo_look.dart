import 'package:material_ui/material_ui.dart';

import '../config/film_grain.dart';
import '../config/photo_filters.dart';

/// [child] (a photo) seen through [filter]: its colour matrix, then its film
/// grain on top. Instant (no compositing), so screens can preview a look.
/// [PhotoFilter.original] returns [child] unchanged. A look with a LUT needs
/// its photo wrapped in `LutImage.of` as well; only the grain is added here.
class PhotoLook extends StatelessWidget {
  const PhotoLook({super.key, required this.filter, required this.child});

  final PhotoFilter filter;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    var out = child;
    final colorFilter = filter.colorFilter;
    if (colorFilter != null) {
      out = ColorFiltered(colorFilter: colorFilter, child: out);
    }
    if (filter.grain > 0) {
      out = CustomPaint(
        key: const Key('film-grain'),
        foregroundPainter: _GrainPainter(filter.grain),
        child: out,
      );
    }
    return out;
  }
}

class _GrainPainter extends CustomPainter {
  _GrainPainter(this.strength);

  final double strength;

  @override
  void paint(Canvas canvas, Size size) =>
      FilmGrain.paint(canvas, Offset.zero & size, strength);

  @override
  bool shouldRepaint(_GrainPainter old) => old.strength != strength;
}
