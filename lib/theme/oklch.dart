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

/// The OKLCH coordinates of [color] (alpha ignored), inverse of [oklch].
/// Hue is 0 for greys.
({double l, double c, double h}) toOklch(Color color) {
  double linear(double v) =>
      v <= 0.04045 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  final r = linear(color.r), g = linear(color.g), b = linear(color.b);
  double cbrt(double v) =>
      (v < 0 ? -math.pow(-v, 1 / 3) : math.pow(v, 1 / 3)).toDouble();
  final l1 = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b);
  final m1 = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b);
  final s1 = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b);
  final l = 0.2104542553 * l1 + 0.7936177850 * m1 - 0.0040720468 * s1;
  final a = 1.9779984951 * l1 - 2.4285922050 * m1 + 0.4505937099 * s1;
  final bb = 0.0259040371 * l1 + 0.7827717662 * m1 - 0.8086757660 * s1;
  final c = math.sqrt(a * a + bb * bb);
  var h = c < 1e-4 ? 0.0 : math.atan2(bb, a) * 180 / math.pi;
  if (h < 0) h += 360;
  return (l: l, c: c, h: h);
}
