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

  test('texture: see-through white and black specks, made once', () async {
    final texture = FilmGrain.texture;
    expect(texture.width, FilmGrain.textureWidth);
    expect(texture.height, FilmGrain.textureHeight);
    expect(identical(FilmGrain.texture, texture), isTrue);
    final data = await texture.toByteData(
      format: ui.ImageByteFormat.rawStraightRgba,
    );
    final px = data!.buffer.asUint8List();
    final white = <int>[], black = <int>[]; // their opacities
    for (var i = 0; i < px.length; i += 4) {
      if (px[i + 3] == 0) continue;
      (px[i] > 127 ? white : black).add(px[i + 3]);
    }
    expect(white.length / (white.length + black.length), closeTo(0.5, 0.05));
    expect(black.toSet().length, greaterThan(10));
    double mean(List<int> v) => v.reduce((a, b) => a + b) / v.length;
    expect(mean(white), lessThan(mean(black)), reason: 'white stands out more');
  });

  test('a very tall photo is covered to the bottom', () async {
    final recorder = ui.PictureRecorder();
    const rect = Rect.fromLTWH(0, 0, 50, 400);
    final canvas = Canvas(recorder)
      ..drawRect(rect, Paint()..color = const Color(0xFF808080));
    FilmGrain.paint(canvas, rect, 0.5, seed: 5);
    final px = await greys(await recorder.endRecording().toImage(50, 400));
    expect(px.sublist(380 * 50).toSet().length, greaterThan(3));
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
