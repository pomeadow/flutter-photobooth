import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Converts an OKLCH colour to an sRGB [Color], like CSS `oklch(l c h)`.
///
/// [l] is lightness 0–1, [c] chroma (about 0–0.37), [h] hue in degrees.
/// Colours outside sRGB keep their lightness and hue: chroma is lowered
/// (binary search) until the colour fits, rather than clipping each channel.
Color oklch(double l, double c, double h, [double alpha = 1]) {
  var rgb = _linearSrgb(l, c, h);
  if (!_inGamut(rgb)) {
    var lo = 0.0, hi = c;
    for (var i = 0; i < 24; i++) {
      final mid = (lo + hi) / 2;
      if (_inGamut(_linearSrgb(l, mid, h))) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    rgb = _linearSrgb(l, lo, h);
  }
  int channel(double v) =>
      (_gamma(v.clamp(0.0, 1.0)) * 255).round().clamp(0, 255);
  return Color.fromARGB(
    (alpha.clamp(0.0, 1.0) * 255).round(),
    channel(rgb[0]),
    channel(rgb[1]),
    channel(rgb[2]),
  );
}

/// OKLCH → OKLab → linear sRGB (Björn Ottosson's matrices).
List<double> _linearSrgb(double l, double c, double h) {
  final rad = h * math.pi / 180;
  final a = c * math.cos(rad), b = c * math.sin(rad);
  final l1 = math.pow(l + 0.3963377774 * a + 0.2158037573 * b, 3).toDouble();
  final m1 = math.pow(l - 0.1055613458 * a - 0.0638541728 * b, 3).toDouble();
  final s1 = math.pow(l - 0.0894841775 * a - 1.2914855480 * b, 3).toDouble();
  return [
    4.0767416621 * l1 - 3.3077115913 * m1 + 0.2309699292 * s1,
    -1.2684380046 * l1 + 2.6097574011 * m1 - 0.3413193965 * s1,
    -0.0041960863 * l1 - 0.7034186147 * m1 + 1.7076147010 * s1,
  ];
}

bool _inGamut(List<double> rgb) =>
    rgb.every((v) => v >= -1e-4 && v <= 1 + 1e-4);

double _gamma(double v) =>
    v <= 0.0031308 ? 12.92 * v : 1.055 * math.pow(v, 1 / 2.4) - 0.055;
