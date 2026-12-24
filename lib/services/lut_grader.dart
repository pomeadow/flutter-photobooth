import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';

import '../config/photo_filters.dart';

/// Recolours whole photos with a look's HaldCLUT ([PhotoFilter.lut]), using
/// `shaders/hald_lut.frag`.
abstract final class LutGrader {
  static const _shader = 'shaders/hald_lut.frag';

  static Future<ui.FragmentProgram>? _program;
  static final Map<String, Future<ui.Image>> _luts = {};

  /// Loads the shader and every look's LUT, one at a time, so the first guest
  /// to reach the looks doesn't wait. Never throws: what fails is logged and
  /// loaded again when a look needs it.
  static Future<void> preload() async {
    final clock = Stopwatch()..start();
    var loaded = 0;
    for (final filter in PhotoFilter.presets) {
      final asset = filter.lut;
      if (asset == null) continue;
      try {
        await _load(asset);
        loaded++;
      } catch (error) {
        debugPrint('LutGrader: ${filter.id} not loaded: $error');
      }
    }
    debugPrint(
      'LutGrader: $loaded LUTs loaded in ${clock.elapsedMilliseconds} ms',
    );
  }

  /// The shader and the LUT, each loaded once and kept.
  static Future<(ui.FragmentProgram, ui.Image)> _load(String asset) async {
    try {
      final program = await (_program ??= ui.FragmentProgram.fromAsset(
        _shader,
      ));
      return (program, await (_luts[asset] ??= _decode(asset)));
    } catch (_) {
      // Load again next time.
      _program = null;
      _luts.remove(asset);
      rethrow;
    }
  }

  /// [photo] in [filter]'s colours, at the same size; the caller disposes it.
  /// Null when the look has no LUT, or it can't be used (logged): draw
  /// [photo] itself then, so a guest is never stopped by a look. [seed]
  /// changes the pattern of [PhotoFilter.fineGrain].
  static Future<ui.Image?> grade(
    ui.Image photo,
    PhotoFilter filter, {
    int seed = 0,
  }) async {
    final asset = filter.lut;
    if (asset == null) return null;
    try {
      final (program, lut) = await _load(asset);
      final width = photo.width.toDouble(), height = photo.height.toDouble();
      final shader = program.fragmentShader()
        ..setFloat(0, width)
        ..setFloat(1, height)
        ..setFloat(2, filter.strength)
        ..setFloat(3, filter.fineGrain)
        ..setFloat(4, seed.toDouble())
        ..setImageSampler(0, photo)
        ..setImageSampler(1, lut);
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder).drawRect(
        ui.Rect.fromLTWH(0, 0, width, height),
        ui.Paint()..shader = shader,
      );
      final picture = recorder.endRecording();
      try {
        return await picture.toImage(photo.width, photo.height);
      } finally {
        picture.dispose();
        shader.dispose();
      }
    } catch (error) {
      debugPrint('LutGrader: ${filter.id} not applied: $error');
      return null;
    }
  }

  static Future<ui.Image> _decode(String asset) async {
    final data = await rootBundle.load(asset);
    final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
    try {
      return (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
    }
  }
}

/// [source] recoloured by a LUT look, for `Image` widgets. Recoloured once
/// per photo and look, then kept in Flutter's image cache.
class LutImage extends ImageProvider<LutImageKey> {
  const LutImage._(this.source, this.filter);

  /// [source] itself for looks without a LUT.
  static ImageProvider of(ImageProvider source, PhotoFilter filter) =>
      filter.lut == null ? source : LutImage._(source, filter);

  final ImageProvider source;
  final PhotoFilter filter;

  @override
  Future<LutImageKey> obtainKey(ImageConfiguration configuration) => source
      .obtainKey(configuration)
      .then((key) => LutImageKey._(key, filter, source, configuration));

  @override
  ImageStreamCompleter loadImage(
    LutImageKey key,
    ImageDecoderCallback decode,
  ) => OneFrameImageStreamCompleter(_load(key));

  static Future<ImageInfo> _load(LutImageKey key) async {
    final loaded = Completer<ImageInfo>();
    final stream = key._source.resolve(key._configuration);
    final listener = ImageStreamListener(
      (info, _) => loaded.isCompleted ? info.dispose() : loaded.complete(info),
      onError: (error, stack) {
        if (!loaded.isCompleted) loaded.completeError(error, stack);
      },
    );
    stream.addListener(listener);
    try {
      final info = await loaded.future;
      final graded = await LutGrader.grade(info.image, key._filter);
      if (graded == null) return info;
      final scale = info.scale;
      info.dispose();
      return ImageInfo(image: graded, scale: scale);
    } finally {
      stream.removeListener(listener);
    }
  }
}

/// Image cache key of a [LutImage]: the source's own key and the look.
@immutable
class LutImageKey {
  const LutImageKey._(
    this._sourceKey,
    this._filter,
    this._source,
    this._configuration,
  );

  final Object _sourceKey;
  final PhotoFilter _filter;
  final ImageProvider _source;
  final ImageConfiguration _configuration;

  @override
  bool operator ==(Object other) =>
      other is LutImageKey &&
      other._sourceKey == _sourceKey &&
      other._filter.id == _filter.id;

  @override
  int get hashCode => Object.hash(_sourceKey, _filter.id);
}
