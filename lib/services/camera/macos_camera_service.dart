import 'dart:typed_data';

import 'package:camera_macos/camera_macos.dart';
// Not exported by camera_macos, but needed: only the method-channel class
// lets takePicture() choose the format. The plugin's own controller always
// asks for TIFF, which Flutter's image decoder can't read.
import 'package:camera_macos/camera_macos_method_channel.dart';
import 'package:material_ui/material_ui.dart';

import 'camera_service.dart';

/// What [MacosCameraService] needs from the `camera_macos` plugin — a thin
/// seam so tests don't touch the platform.
abstract class MacCameraBackend {
  /// Video devices in system order (what [CameraConfig.index] indexes):
  /// their ids and names.
  Future<List<({String id, String name})>> listVideoDevices();

  /// Starts [deviceId]; returns the preview texture id and frame size.
  Future<({int textureId, Size size})> start(
    String deviceId,
    PictureResolution resolution,
  );

  Future<Uint8List> takeJpeg(PictureResolution resolution);

  /// Starts streaming preview frames (ARGB) to [onFrame].
  Future<void> startFrames(void Function(PreviewFrame frame) onFrame);

  Future<void> stopFrames();

  Future<void> destroy();
}

class CameraMacosBackend implements MacCameraBackend {
  final MethodChannelCameraMacOS _plugin = MethodChannelCameraMacOS();

  @override
  Future<List<({String id, String name})>> listVideoDevices() async {
    final devices = await _plugin.listDevices(
      deviceType: CameraMacOSDeviceType.video,
    );
    return [
      for (final d in devices)
        (id: d.deviceId, name: d.localizedName ?? d.deviceId),
    ];
  }

  @override
  Future<({int textureId, Size size})> start(
    String deviceId,
    PictureResolution resolution,
  ) async {
    final args = await _plugin.initialize(
      deviceId: deviceId,
      cameraMacOSMode: CameraMacOSMode.photo,
      enableAudio: false,
      pictureFormat: PictureFormat.jpg,
      resolution: resolution,
      // Plugin default is true. The service is never mirrored — the camera
      // screen mirrors the preview itself.
      isVideoMirrored: false,
    );
    final textureId = args?.textureId;
    if (args == null || textureId == null) {
      throw CameraException('Camera did not provide a preview');
    }
    return (textureId: textureId, size: args.size);
  }

  @override
  Future<Uint8List> takeJpeg(PictureResolution resolution) async {
    final file = await _plugin.takePicture(
      format: PictureFormat.jpg,
      resolution: resolution,
    );
    final bytes = file?.bytes;
    if (bytes == null || bytes.isEmpty) {
      throw CameraException('Camera returned no image');
    }
    return bytes;
  }

  @override
  Future<void> startFrames(void Function(PreviewFrame frame) onFrame) =>
      _plugin.startImageStream(
        (image) {
          if (image == null) return;
          // The camera delivers BGRA, but the plugin redraws each frame into
          // an alpha-first NSBitmapImageRep, so the bytes are A, R, G, B.
          // (A pure-red pixel reads 255 255 0 0; the first real run saw
          // scrambled colours and no hands when this was taken as BGRA.)
          onFrame(
            PreviewFrame(
              width: image.width,
              height: image.height,
              bytesPerRow: image.bytesPerRow,
              bytes: image.bytes,
              order: PixelOrder.argb,
            ),
          );
        },
        onError: (dynamic error) =>
            debugPrint('MacosCameraService: frame stream error: $error'),
      );

  @override
  Future<void> stopFrames() => _plugin.stopImageStream();

  @override
  Future<void> destroy() async {
    await _plugin.destroy();
  }
}

/// Real camera on **macOS** via `camera_macos` (the official `camera`
/// plugin has no macOS support).
///
/// Starts the camera directly through the plugin (no `CameraMacOSView`), so
/// it opens at app launch like the other camera services, and shows the
/// preview with Flutter's [Texture].
///
/// The device is chosen by [CameraChoice.pick] (external first, by name);
/// Macs report no lens direction, so [CameraConfig.facing] is ignored.
class MacosCameraService extends CameraService {
  MacosCameraService({
    this.config = const CameraConfig(),
    super.warmUp,
    MacCameraBackend? backend,
  }) : _backend = backend ?? CameraMacosBackend();

  final CameraConfig config;
  final MacCameraBackend _backend;

  int? _textureId;
  Size? _size;

  /// Plugin resolution for a configured height: 1080 → veryHigh
  /// (1920×1080), >1080 → ultraHigh, 720 → high, 540 → medium, else low.
  static PictureResolution resolutionFor(int height) {
    if (height > 1080) return PictureResolution.ultraHigh;
    if (height > 720) return PictureResolution.veryHigh;
    if (height > 540) return PictureResolution.high;
    if (height > 480) return PictureResolution.medium;
    return PictureResolution.low;
  }

  PictureResolution get _resolution => resolutionFor(config.height);

  @override
  Future<void> openDevice() async {
    final listed = await _backend.listVideoDevices();
    // Macs report no lens direction or built-in flag: names decide.
    final devices = [for (final d in listed) CameraDevice(name: d.name)];
    final chosen = CameraChoice.pick(devices, config);
    reportChoice(devices, chosen);
    final started = await _backend.start(listed[chosen].id, _resolution);
    _textureId = started.textureId;
    _size = started.size;
    debugPrint(
      'MacosCameraService: preview texture ${started.textureId}, '
      'size ${started.size.width.toInt()}x${started.size.height.toInt()}',
    );
  }

  @override
  Future<void> closeDevice() async {
    if (_textureId == null) return;
    _textureId = null;
    _size = null;
    await _backend.destroy();
  }

  @override
  Future<CapturedPhoto> takePicture() async =>
      CapturedPhoto(await _backend.takeJpeg(_resolution), extension: 'jpg');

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
          // Contained and centred, like Python's KeepAspectRatio.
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
    closeDevice();
    super.dispose();
  }
}
