import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_photobooth/config/photo_filters.dart';
import 'package:flutter_photobooth/services/lut_grader.dart';
import 'package:flutter_test/flutter_test.dart';

Future<ui.Image> pixels(List<List<int>> colours) {
  final done = Completer<ui.Image>();
  ui.decodeImageFromPixels(
    Uint8List.fromList([
      for (final c in colours) ...[...c, 255],
    ]),
    colours.length,
    1,
    ui.PixelFormat.rgba8888,
    done.complete,
  );
  return done.future;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'Velvia 100 reads the HaldCLUT layout, blended at its strength',
    () async {
      final photo = await pixels([
        [127, 127, 127],
        [203, 152, 127],
        [255, 255, 255],
      ]);
      final graded = await LutGrader.grade(photo, PhotoFilter.velvia);
      expect(graded, isNotNull);
      final out = (await graded!.toByteData())!.buffer.asUint8List();
      // The LUT's own values: grey → 132, skin → (230, 165, 129).
      final expected = [
        [131, 131, 131],
        [224, 163, 128],
        [255, 255, 255],
      ];
      for (final (i, colour) in expected.indexed) {
        for (final (c, value) in colour.indexed) {
          expect(out[i * 4 + c], closeTo(value, 3), reason: 'colour $i, $c');
        }
      }
    },
  );

  test('looks without a LUT are left alone', () async {
    final photo = await pixels([
      [10, 20, 30],
    ]);
    expect(await LutGrader.grade(photo, PhotoFilter.warm), isNull);
  });
}
