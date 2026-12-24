import 'dart:math' as math;
import 'dart:typed_data';

/// Shrinks an RGBA photo to exactly [outWidth]×[outHeight], cropping the
/// centre to fill it (cover), then sharpens it lightly. Pure Dart, so it can
/// run in an isolate.
///
/// Lanczos (as py-photobooth used) keeps more detail than the engine's own
/// shrinking, and the exact size means the sheet draws the photo pixel for
/// pixel, with no second resampling. Only for shrinking: the source must be
/// at least the output size.
Uint8List shrinkPhoto(
  Uint8List rgba,
  int width,
  int height,
  int outWidth,
  int outHeight, {
  double sharpness = photoSharpness,
}) {
  final scale = math.max(outWidth / width, outHeight / height);
  final xs = _weights(width, outWidth, scale);
  final ys = _weights(height, outHeight, scale);

  // Rows first, only the source rows the output needs.
  final top = ys.first.start;
  final bottom = ys.last.start + ys.last.weights.length;
  final rows = Float32List((bottom - top) * outWidth * 3);
  var o = 0;
  for (var y = top; y < bottom; y++) {
    for (final x in xs) {
      var r = 0.0, g = 0.0, b = 0.0;
      var i = (y * width + x.start) * 4;
      for (final w in x.weights) {
        r += w * rgba[i];
        g += w * rgba[i + 1];
        b += w * rgba[i + 2];
        i += 4;
      }
      rows[o++] = r;
      rows[o++] = g;
      rows[o++] = b;
    }
  }
  final out = Float32List(outWidth * outHeight * 3);
  final stride = outWidth * 3;
  for (var y = 0; y < outHeight; y++) {
    var row = (ys[y].start - top) * stride;
    for (final w in ys[y].weights) {
      final to = y * stride;
      for (var i = 0; i < stride; i++) {
        out[to + i] += w * rows[row + i];
      }
      row += stride;
    }
  }
  return _sharpened(out, outWidth, outHeight, sharpness);
}

/// How much edge contrast is added (0 = none).
const double photoSharpness = 0.5;

/// Brightness differences (0–255) up to this are left alone, so noise in
/// dark areas isn't sharpened.
const double _threshold = 2;

/// Most an edge may be brightened or darkened, so it gets no visible halo.
const double _limit = 24;

typedef _Weights = ({int start, List<double> weights});

/// For each output pixel, the source pixels it is made from.
List<_Weights> _weights(int size, int outSize, double scale) {
  final offset = (size - outSize / scale) / 2; // the centre crop
  final reach = 3 / scale;
  return List.generate(outSize, (i) {
    final centre = offset + (i + 0.5) / scale - 0.5;
    final start = math.max(0, (centre - reach).ceil());
    final end = math.min(size - 1, (centre + reach).floor());
    final weights = [
      for (var s = start; s <= end; s++) _lanczos3((s - centre) * scale),
    ];
    final sum = weights.fold(0.0, (a, b) => a + b);
    return (start: start, weights: [for (final w in weights) w / sum]);
  });
}

double _lanczos3(double x) {
  if (x == 0) return 1;
  if (x.abs() >= 3) return 0;
  final p = math.pi * x;
  return 3 * math.sin(p) * math.sin(p / 3) / (p * p);
}

/// Unsharp mask on brightness only (no coloured edges), against a 3×3 blur;
/// returns opaque RGBA.
Uint8List _sharpened(Float32List rgb, int width, int height, double amount) {
  final luma = Float32List(width * height);
  for (var i = 0, p = 0; i < luma.length; i++, p += 3) {
    luma[i] = 0.2126 * rgb[p] + 0.7152 * rgb[p + 1] + 0.0722 * rgb[p + 2];
  }
  final out = Uint8List(width * height * 4);
  for (var y = 0; y < height; y++) {
    final up = math.max(0, y - 1) * width;
    final mid = y * width;
    final down = math.min(height - 1, y + 1) * width;
    for (var x = 0; x < width; x++) {
      final l = math.max(0, x - 1), r = math.min(width - 1, x + 1);
      final blur =
          (luma[up + l] + luma[up + r] + luma[down + l] + luma[down + r]) / 16 +
          (luma[up + x] + luma[down + x] + luma[mid + l] + luma[mid + r]) / 8 +
          luma[mid + x] / 4;
      final edge = luma[mid + x] - blur;
      final add = edge.abs() <= _threshold
          ? 0.0
          : ((edge - edge.sign * _threshold) * amount * 2).clamp(
              -_limit,
              _limit,
            );
      final from = (mid + x) * 3, to = (mid + x) * 4;
      for (var c = 0; c < 3; c++) {
        out[to + c] = (rgb[from + c] + add).round().clamp(0, 255);
      }
      out[to + 3] = 255;
    }
  }
  return out;
}
