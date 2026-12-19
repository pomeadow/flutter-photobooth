import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

/// Film grain for the Film look (step 27): a tiling grey noise texture drawn
/// over a photo with [ui.BlendMode.overlay] (mid-grey = no change, lighter
/// noise brightens, darker darkens), so it works on any colour look.
///
/// Grain size follows the photo, not the output: about [grainsAcross] grains
/// across the photo's width, so the print, the GIF and the on-screen preview
/// look alike at their own sizes.
abstract final class FilmGrain {
  /// Texture side in texels (it tiles).
  static const int size = 256;

  /// Grains across a photo's width.
  static const double grainsAcross = 320;

  static ui.Image? _texture;

  /// The noise texture: made once (synchronously, so widgets can paint it on
  /// their first frame), kept for the app's life (256×256, 256 KB).
  static ui.Image get texture => _texture ??= _makeTexture();

  static ui.Image _makeTexture() {
    // Grey levels around mid-grey, roughly Gaussian (sum of 3 uniforms), in
    // 32 steps so each step is one drawRawPoints call.
    const levels = 32;
    final random = math.Random(27); // fixed: the same grain every run
    final buckets = List.generate(levels, (_) => <double>[]);
    for (var y = 0; y < size; y++) {
      for (var x = 0; x < size; x++) {
        final g =
            (random.nextDouble() + random.nextDouble() + random.nextDouble()) /
            3;
        final level = (g * levels).floor().clamp(0, levels - 1);
        buckets[level]
          ..add(x + 0.5)
          ..add(y + 0.5);
      }
    }
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    for (var level = 0; level < levels; level++) {
      if (buckets[level].isEmpty) continue;
      final v = ((level + 0.5) / levels * 255).round();
      canvas.drawRawPoints(
        ui.PointMode.points,
        Float32List.fromList(buckets[level]),
        ui.Paint()
          ..color = ui.Color.fromARGB(255, v, v, v)
          ..strokeWidth = 1
          ..strokeCap = ui.StrokeCap.square
          ..isAntiAlias = false,
      );
    }
    final picture = recorder.endRecording();
    try {
      return picture.toImageSync(size, size);
    } finally {
      picture.dispose();
    }
  }

  /// Draws grain of [strength] (0–1) over [rect] on [canvas]. [seed] shifts
  /// the texture, so each GIF frame or print slot gets different grain.
  static void paint(
    ui.Canvas canvas,
    ui.Rect rect,
    double strength, {
    int seed = 0,
  }) {
    if (strength <= 0 || rect.isEmpty) return;
    final scale = rect.width / grainsAcross; // output px per texel
    final shift = ui.Offset(seed * 97.0 % size, seed * 61.0 % size) * scale;
    final matrix = Float64List.fromList([
      scale, 0, 0, 0, //
      0, scale, 0, 0, //
      0, 0, 1, 0, //
      rect.left - shift.dx, rect.top - shift.dy, 0, 1,
    ]);
    canvas
      ..save()
      ..clipRect(rect)
      ..drawRect(
        rect,
        ui.Paint()
          ..shader = ui.ImageShader(
            texture,
            ui.TileMode.repeated,
            ui.TileMode.repeated,
            matrix,
            filterQuality: ui.FilterQuality.low,
          )
          // The paint's alpha scales the shader: the grain's strength.
          ..color = ui.Color.fromRGBO(0, 0, 0, strength.clamp(0, 1))
          ..blendMode = ui.BlendMode.overlay,
      )
      ..restore();
  }
}
