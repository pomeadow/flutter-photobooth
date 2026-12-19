import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_photobooth/config/film_grain.dart';
import 'package:flutter_test/flutter_test.dart';

Future<List<int>> greys(ui.Image image) async {
  final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  final bytes = data!.buffer.asUint8List();
  return [for (var i = 0; i < bytes.length; i += 4) bytes[i]];
}

Future<ui.Image> paintOnGrey({required double strength, int seed = 0}) {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)
    ..drawRect(
      const Rect.fromLTWH(0, 0, 200, 100),
      Paint()..color = const Color(0xFF808080),
    );
  FilmGrain.paint(
    canvas,
    const Rect.fromLTWH(0, 0, 100, 100),
    strength,
    seed: seed,
  );
  return recorder.endRecording().toImage(200, 100);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('texture: square, grey noise around mid-grey, made once', () async {
    final texture = FilmGrain.texture;
    expect(texture.width, FilmGrain.size);
    expect(texture.height, FilmGrain.size);
    expect(identical(FilmGrain.texture, texture), isTrue);
    final values = await greys(texture);
    final mean = values.reduce((a, b) => a + b) / values.length;
    expect(mean, closeTo(128, 8));
    expect(values.toSet().length, greaterThan(15));
  });

  test('paint speckles inside the rect only; 0 = nothing', () async {
    final image = await paintOnGrey(strength: 0.35);
    final px = await greys(image);
    final inside = {for (var x = 0; x < 100; x++) px[50 * 200 + x]};
    final outside = {for (var x = 100; x < 200; x++) px[50 * 200 + x]};
    expect(inside.length, greaterThan(5));
    expect(outside, {128});

    final none = await greys(await paintOnGrey(strength: 0));
    expect(none.toSet(), {128});
  });

  test('a different seed gives different grain', () async {
    final a = await greys(await paintOnGrey(strength: 0.35));
    final b = await greys(await paintOnGrey(strength: 0.35, seed: 1));
    expect(a, isNot(b));
  });
}
