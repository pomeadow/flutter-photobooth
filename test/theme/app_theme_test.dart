import 'package:flutter_photobooth/theme/app_theme.dart';
import 'package:flutter_photobooth/theme/oklch.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Each channel within 1/255 of the other.
Matcher sameColour(Color expected) => predicate<Color>(
  (c) =>
      (c.r - expected.r).abs() <= 1.01 / 255 &&
      (c.g - expected.g).abs() <= 1.01 / 255 &&
      (c.b - expected.b).abs() <= 1.01 / 255 &&
      (c.a - expected.a).abs() <= 1.01 / 255,
  'colour close to $expected',
);

void main() {
  group('oklch', () {
    test('matches CSS reference values', () {
      expect(oklch(0.628, 0.2577, 29.23), sameColour(const Color(0xFFFF0000)));
      expect(oklch(1, 0, 0), sameColour(const Color(0xFFFFFFFF)));
      expect(oklch(0, 0, 0), sameColour(const Color(0xFF000000)));
      expect(oklch(0.5, 0, 0), sameColour(const Color(0xFF636363)));
    });

    test('out-of-gamut chroma is lowered, not clipped per channel', () {
      final c = oklch(0.6, 0.4, 150); // far outside sRGB
      expect(c.a, 1);
      // Stays green: green clearly leads.
      expect(c.g, greaterThan(c.r));
      expect(c.g, greaterThan(c.b));
    });

    test('alpha', () {
      expect(oklch(1, 0, 0, 0.5).a, closeTo(0.5, 1 / 255));
    });
  });

  test('AppColors match their OKLCH sources', () {
    expect(AppColors.red, sameColour(oklch(0.48, 0.15, 22)));
    expect(AppColors.redHover, sameColour(oklch(0.54, 0.15, 22)));
    expect(AppColors.redPressed, sameColour(oklch(0.41, 0.15, 22)));
    expect(AppColors.gold, sameColour(oklch(0.8, 0.11, 85)));
    expect(AppColors.pine, sameColour(oklch(0.42, 0.1, 155)));
    expect(AppColors.background, sameColour(oklch(0.985, 0.008, 80)));
  });
}
