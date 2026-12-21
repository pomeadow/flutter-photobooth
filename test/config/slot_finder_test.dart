import 'dart:typed_data';

import 'package:flutter_photobooth/config/slot_finder.dart';
import 'package:flutter_photobooth/config/templates.dart';
import 'package:flutter/painting.dart' show Size;
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

/// A navy 1200×1800 frame with white windows at [slots].
Uint8List frameWithWindows(List<List<int>> slots, {bool jpg = false}) {
  final image = img.Image(width: 1200, height: 1800)
    ..clear(img.ColorRgb8(22, 45, 62));
  for (final [x, y, w, h] in slots) {
    img.fillRect(
      image,
      x1: x,
      y1: y,
      x2: x + w - 1,
      y2: y + h - 1,
      color: img.ColorRgb8(255, 255, 255),
    );
  }
  return jpg ? img.encodeJpg(image, quality: 92) : img.encodePng(image);
}

const strip = [
  [40, 80, 500, 330],
  [40, 450, 500, 330],
  [40, 820, 500, 330],
  [40, 1190, 500, 330],
  [640, 80, 500, 330],
  [640, 450, 500, 330],
  [640, 820, 500, 330],
  [640, 1190, 500, 330],
];

void main() {
  test('finds the windows column by column, photos = first column', () {
    final found = detectSlotsSync(frameWithWindows(strip))!;
    expect((found.width, found.height), (1200, 1800));
    expect(found.slots, strip);
    expect(found.photos, 4);
  });

  test('copes with JPG noise to within a pixel', () {
    final found = detectSlotsSync(frameWithWindows(strip, jpg: true))!;
    expect(found.slots.length, 8);
    for (final (i, s) in found.slots.indexed) {
      for (var k = 0; k < 4; k++) {
        expect(s[k], closeTo(strip[i][k], 2), reason: 'slot $i[$k]');
      }
    }
  });

  test('finds transparent windows (any colour stored under them)', () {
    final image = img.Image(width: 1200, height: 1800, numChannels: 4)
      ..clear(img.ColorRgba8(22, 45, 62, 255));
    for (final s in strip) {
      img.fillRect(
        image,
        x1: s[0],
        y1: s[1],
        x2: s[0] + s[2] - 1,
        y2: s[1] + s[3] - 1,
        color: img.ColorRgba8(0, 0, 0, 0), // see-through, black underneath
        alphaBlend: false, // replace the pixels, don't blend nothing over them
      );
    }
    final found = detectSlotsSync(img.encodePng(image))!;
    expect(found.photos, 4);
    expect(found.slots, strip);
  });

  test('transparent windows on a white background: only the windows', () {
    // Like the user's mock: near-white paper, transparent windows.
    final image = img.Image(width: 1200, height: 1800, numChannels: 4)
      ..clear(img.ColorRgba8(253, 254, 255, 255));
    for (final s in strip) {
      img.fillRect(
        image,
        x1: s[0],
        y1: s[1],
        x2: s[0] + s[2] - 1,
        y2: s[1] + s[3] - 1,
        color: img.ColorRgba8(0, 0, 0, 0),
        alphaBlend: false,
      );
    }
    final found = detectSlotsSync(img.encodePng(image))!;
    expect(found.slots, strip);
    expect(found.photos, 4);
  });

  test('black windows are not windows', () {
    final image = img.Image(width: 1200, height: 1800)
      ..clear(img.ColorRgb8(22, 45, 62));
    img.fillRect(
      image,
      x1: 40,
      y1: 80,
      x2: 539,
      y2: 409,
      color: img.ColorRgb8(0, 0, 0),
    );
    expect(detectSlotsSync(img.encodePng(image)), isNull);
  });

  test('no windows or not an image → null', () {
    expect(detectSlotsSync(frameWithWindows([])), isNull);
    expect(detectSlotsSync(Uint8List.fromList([1, 2, 3])), isNull);
  });

  test('detectSlots runs in an isolate', () async {
    final found = await detectSlots(frameWithWindows(strip));
    expect(found!.slots, strip);
  });

  test('slotsJson is a valid frame JSON', () {
    final json = slotsJson(4, strip);
    final layout = FrameLayout.fromJson(
      json,
      size: const Size(1200, 1800),
      source: 'x.json',
    );
    expect(layout.photosToSelect, 4);
    expect(layout.slots.first, const PhotoSlot(40, 80, 500, 330));
    expect(json, contains('\n    [40, 450, 500, 330],\n'));
  });
}
