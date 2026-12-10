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

  test('withBleed grows every slot, kept inside the frame', () {
    const layout = FrameLayout(
      photosToSelect: 1,
      size: Size(1200, 1800),
      slots: [PhotoSlot(2, 100, 500, 330), PhotoSlot(600, 1500, 598, 299)],
      previewFull: true,
    );
    final grown = layout.withBleed(4);
    expect(grown.slots, const [
      PhotoSlot(0, 96, 506, 338),
      PhotoSlot(596, 1496, 604, 304),
    ]);
    expect(grown.previewFull, isTrue);
    expect(identical(layout.withBleed(0), layout), isTrue);
  });
}
