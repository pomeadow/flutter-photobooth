import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;

/// An asset bundle holding [files] (path → bytes), with a manifest.
///
/// Lets tests build a `TemplateCatalog` and a `CompositeService` from
/// synthetic frames, independent of the artwork in `assets/templates/`.
class FakeBundle extends CachingAssetBundle {
  FakeBundle(this.files);

  final Map<String, List<int>> files;

  @override
  Future<ByteData> load(String key) async {
    if (key == 'AssetManifest.bin') {
      final manifest = {
        for (final path in files.keys)
          path: [
            {'asset': path},
          ],
      };
      return const StandardMessageCodec().encodeMessage(manifest)!;
    }
    final bytes = files[key];
    if (bytes == null) throw StateError('Unable to load asset: $key');
    return ByteData.sublistView(Uint8List.fromList(bytes));
  }
}

/// A solid frame image (red at pixel 10,10), PNG or JPG.
List<int> frameImage(int w, int h, {bool jpg = false}) {
  final image = img.Image(width: w, height: h)
    ..clear(img.ColorRgb8(200, 20, 30));
  return jpg ? img.encodeJpg(image) : img.encodePng(image);
}

/// A bundle with one py-photobooth frame of each layout
/// (`photo_frame_horizontal_01.png` 1800×1200, `photo_frame_vertical_01.png`
/// 1200×1800), for tests of the legacy layouts.
FakeBundle legacyFrameBundle() => FakeBundle({
  'assets/templates/photo_frame_horizontal_01.png': frameImage(1800, 1200),
  'assets/templates/photo_frame_vertical_01.png': frameImage(1200, 1800),
});
