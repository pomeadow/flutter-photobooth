import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

/// Film grain for the film looks (step 27): faint white and black specks
/// drawn over a photo, so it works on any colour look.
///
/// **Keep it a plain image drawn with normal blending.** The first version
/// (a small tiled shader with [ui.BlendMode.overlay]) took ~150 ms a frame
/// for the Look screen's photos on an Intel Mac; this takes ~1.5 ms. Either
/// the tiling or the overlay alone is still far too slow there.
///
/// Grain size follows the photo, not the output: about [grainsAcross] grains
/// across the photo's width, so the print, the GIF and the on-screen preview
/// look alike at their own sizes.
abstract final class FilmGrain {
  /// The noise pattern's side in grains; [texture] repeats it.
  static const int size = 256;

  /// Grains across a photo's width.
  static const double grainsAcross = 320;

  /// [texture]'s size: room for a photo of any usual shape, plus shifting it
  /// per seed.
  static const int textureWidth = size * 2, textureHeight = size * 3;

  /// White specks are weaker than black ones: at equal strength they stand
  /// out much more in dark areas.
  static const double _whiteShare = 0.5;

  static ui.Image? _texture;

  /// The specks: made once (synchronously, so widgets can paint it on their
  /// first frame), kept for the app's life (512×768, 1.5 MB).
  static ui.Image get texture => _texture ??= _makeTexture();

  static ui.Image _makeTexture() {
    final pattern = _makePattern();
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    for (var y = 0; y < textureHeight; y += size) {
      for (var x = 0; x < textureWidth; x += size) {
        canvas.drawImage(
          pattern,
          ui.Offset(x.toDouble(), y.toDouble()),
          ui.Paint(),
        );
      }
    }
    final picture = recorder.endRecording();
    try {
      return picture.toImageSync(textureWidth, textureHeight);
    } finally {
      picture.dispose();
      pattern.dispose();
    }
  }

  static ui.Image _makePattern() {
    // Levels around mid-grey, roughly Gaussian (sum of 3 uniforms), in 32
    // steps so each step is one drawRawPoints call. Lighter than mid-grey =
    // a white speck, darker = a black one; further from it = more opaque.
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
      final away = ((level + 0.5) / levels - 0.5) * 2; // -1 … 1
      canvas.drawRawPoints(
        ui.PointMode.points,
        Float32List.fromList(buckets[level]),
        ui.Paint()
          ..color = away > 0
              ? ui.Color.fromRGBO(255, 255, 255, away * _whiteShare)
              : ui.Color.fromRGBO(0, 0, 0, -away)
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
    // Texture px shown; a very tall photo gets slightly bigger grains.
    var width = grainsAcross;
    var height = width * rect.height / rect.width;
    if (height > textureHeight) {
      width *= textureHeight / height;
      height = textureHeight.toDouble();
    }
    canvas.drawImageRect(
      texture,
      ui.Rect.fromLTWH(
        seed * 97.0 % (textureWidth - width + 1),
        seed * 61.0 % (textureHeight - height + 1),
        width,
        height,
      ),
      rect,
      ui.Paint()
        ..filterQuality = ui.FilterQuality.low
        // The paint's alpha scales the image's: the grain's strength.
        ..color = ui.Color.fromRGBO(0, 0, 0, strength.clamp(0, 1)),
    );
  }
}
