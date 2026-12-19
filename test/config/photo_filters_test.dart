import 'dart:ui';

import 'package:flutter_photobooth/config/photo_filters.dart';
import 'package:flutter_test/flutter_test.dart';

/// Applies a 4×5 colour matrix to an RGB colour in 0–255.
List<double> apply(List<double> m, List<double> rgb) => [
  for (var row = 0; row < 3; row++)
    m[row * 5] * rgb[0] +
        m[row * 5 + 1] * rgb[1] +
        m[row * 5 + 2] * rgb[2] +
        m[row * 5 + 3] * 255 +
        m[row * 5 + 4],
];

void main() {
  test('presets: Original first, unique ids, 20-value matrices', () {
    final presets = PhotoFilter.presets;
    expect(presets.first, PhotoFilter.original);
    expect(presets.map((f) => f.id).toSet().length, presets.length);
    expect(PhotoFilter.original.matrix, isNull);
    expect(PhotoFilter.original.colorFilter, isNull);
    for (final f in presets.skip(1)) {
      expect(f.matrix, hasLength(20), reason: f.id);
      expect(f.colorFilter, isA<ColorFilter>());
      // Alpha row is untouched.
      expect(f.matrix!.sublist(15), [0, 0, 0, 1, 0], reason: f.id);
    }
  });

  test('only Film has grain', () {
    expect(PhotoFilter.film.grain, greaterThan(0));
    for (final f in PhotoFilter.presets.where((f) => f != PhotoFilter.film)) {
      expect(f.grain, 0, reason: f.id);
    }
  });

  test('labels', () {
    expect(PhotoFilter.presets.map((f) => f.label), [
      'Original',
      'Film',
      'Black & White',
      'Sepia',
      'Warm',
      'Cool',
      'Vintage',
    ]);
  });

  test('Film lifts black and keeps white near white', () {
    final m = PhotoFilter.film.matrix!;
    final black = apply(m, [0, 0, 0]);
    expect(black.every((v) => v > 10), isTrue, reason: '$black');
    expect(black[2], greaterThan(black[0]), reason: 'cool shadows');
    final white = apply(m, [255, 255, 255]);
    expect(white.every((v) => v > 220), isTrue, reason: '$white');
    expect(white[0], greaterThan(white[2]), reason: 'warm highlights');
  });

  test('Black & White turns colours grey', () {
    final out = apply(PhotoFilter.blackAndWhite.matrix!, [200, 40, 90]);
    expect((out[0] - out[1]).abs(), lessThan(0.01));
    expect((out[1] - out[2]).abs(), lessThan(0.01));
  });

  test('byId', () {
    expect(PhotoFilter.byId('film'), PhotoFilter.film);
    expect(PhotoFilter.byId('nope'), PhotoFilter.original);
    expect(PhotoFilter.byId(null), PhotoFilter.original);
  });
}
