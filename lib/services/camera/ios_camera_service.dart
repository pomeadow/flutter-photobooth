import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'camera_service.dart';

/// One camera from the iPad's list.
typedef IosCameraInfo = ({
  String id,
  String name,
  CameraFacing facing,
  bool external,
});

/// What [IosCameraService] needs from the app's own native camera
/// (`ios/Runner/PhotoboothCamera.swift`): a seam so tests don't touch the
/// platform.
abstract class IosCameraBackend {
  /// External cameras (iPadOS 17+) and the built-in ones; may be empty.
  Future<List<IosCameraInfo>> listDevices();

  /// Opens camera [id] at about [height] lines; returns the preview texture
  /// and the frame size.
  Future<({int textureId, Size size})> start(String id, {required int height});

  Future<Uint8List> takeJpeg();

  /// BGRA preview frames (~10 a second) to [onFrame].
  Future<void> startFrames(void Function(PreviewFrame frame) onFrame);

  Future<void> stopFrames();

  Future<void> stop();

  /// Called when the camera fails or is unplugged while running.
  set onError(void Function(String message)? callback);
}

/// [IosCameraBackend] over the `photobooth/camera` channels.
class ChannelIosCameraBackend implements IosCameraBackend {
  ChannelIosCameraBackend() {
    _methods.setMethodCallHandler((call) async {
      if (call.method == 'error') _onError?.call('${call.arguments}');
    });
  }

  static const _methods = MethodChannel('photobooth/camera');
  static const _frames = EventChannel('photobooth/camera/frames');

  void Function(String message)? _onError;
  StreamSubscription<dynamic>? _frameSubscription;

  @override
  set onError(void Function(String message)? callback) => _onError = callback;

  @override
  Future<List<IosCameraInfo>> listDevices() async {
    final list = await _methods.invokeListMethod<Map<dynamic, dynamic>>('list');
    return [
      for (final d in list ?? const <Map<dynamic, dynamic>>[])
        (
          id: d['id'] as String,
          name: d['name'] as String? ?? d['id'] as String,
          facing: switch (d['kind']) {
            'front' => CameraFacing.front,
            'back' => CameraFacing.back,
            _ => CameraFacing.any,
          },
          external: d['kind'] == 'external',
        ),
    ];
  }

  @override
  Future<({int textureId, Size size})> start(
    String id, {
    required int height,
  }) async {
    try {
      final r = await _methods.invokeMapMethod<String, dynamic>('start', {
        'id': id,
        'height': height,
      });
      if (r == null) throw CameraException('Camera did not start');
      return (
        textureId: r['textureId'] as int,
        size: Size(
          (r['width'] as num).toDouble(),
          (r['height'] as num).toDouble(),
        ),
      );
    } on PlatformException catch (e) {
      throw CameraException(e.message ?? e.code);
    }
  }

  @override
  Future<Uint8List> takeJpeg() async {
    try {
      final bytes = await _methods.invokeMethod<Uint8List>('takePicture');
      if (bytes == null || bytes.isEmpty) {
        throw CameraException('Camera returned no image');
      }
      return bytes;
    } on PlatformException catch (e) {
      throw CameraException(e.message ?? e.code);
    }
  }

  /// A frame event from the native side, or null if it isn't one.
  @visibleForTesting
  static PreviewFrame? frameFrom(Object? event) {
    if (event is! Map) return null;
    final bytes = event['bytes'];
    if (bytes is! Uint8List) return null;
    return PreviewFrame(
      width: event['width'] as int,
      height: event['height'] as int,
      bytesPerRow: event['bytesPerRow'] as int,
      bytes: bytes,
    );
  }

  @override
  Future<void> startFrames(void Function(PreviewFrame frame) onFrame) async {
    await _frameSubscription?.cancel();
    _frameSubscription = _frames.receiveBroadcastStream().listen(
      (event) {
        final frame = frameFrom(event);
        if (frame != null) onFrame(frame);
      },
      onError: (Object error) =>
          debugPrint('IosCameraService: frame stream error: $error'),
    );
  }

  @override
  Future<void> stopFrames() async {
    await _frameSubscription?.cancel();
    _frameSubscription = null;
  }

  @override
  Future<void> stop() => _methods.invokeMethod<void>('stop');
}

/// Real camera on **iPad**, through the app's own native camera
/// (`ios/Runner/PhotoboothCamera.swift`, 2026-12-10) instead of the
/// `camera` plugin: the plugin can't see USB webcams, and its frame code
/// crashes with one.
///
/// The device is chosen by [CameraChoice.pick]: `CAMERA_NAME`, then an
/// external (USB-C) camera, then [CameraConfig.facing] (front). The preview
/// is a [Texture], contained and centred; not mirrored.
class IosCameraService extends CameraService {
  IosCameraService({
    this.config = const CameraConfig(facing: CameraFacing.front),
    super.warmUp,
    IosCameraBackend? backend,
  }) : _backend = backend ?? ChannelIosCameraBackend() {
    _backend.onError = reportError;
  }

  final CameraConfig config;
  final IosCameraBackend _backend;

  int? _textureId;
  Size? _size;

  @override
  Future<void> openDevice() async {
    final listed = await _backend.listDevices();
    final devices = [
      for (final d in listed)
        CameraDevice(name: d.name, builtIn: !d.external, facing: d.facing),
    ];
    final chosen = CameraChoice.pick(devices, config);
    reportChoice(devices, chosen);
    final started = await _backend.start(
      listed[chosen].id,
      height: config.height,
    );
    _textureId = started.textureId;
    _size = started.size;
  }

  @override
  Future<void> closeDevice() async {
    _textureId = null;
    _size = null;
    await _backend.stop();
  }

  @override
  Future<CapturedPhoto> takePicture() async =>
      CapturedPhoto(await _backend.takeJpeg(), extension: 'jpg');

  @override
  bool get supportsFrames => true;

  @override
  Future<void> startFrames(void Function(PreviewFrame frame) onFrame) =>
      _backend.startFrames(onFrame);

  @override
  Future<void> stopFrames() => _backend.stopFrames();

  @override
  Widget buildPreview(BuildContext context) {
    final textureId = _textureId;
    final size = _size;
    return ColoredBox(
      color: Colors.black,
      child: textureId == null || size == null || size.isEmpty
          ? const SizedBox.expand()
          : Center(
              child: AspectRatio(
                aspectRatio: size.width / size.height,
                child: Texture(textureId: textureId),
              ),
            ),
    );
  }

  @override
  void dispose() {
    _backend.onError = null;
    closeDevice();
    super.dispose();
  }
}
