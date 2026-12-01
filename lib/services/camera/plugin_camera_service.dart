import 'dart:io';

// Hide the plugin's CameraException: ours (camera_service.dart) is the one
// the app uses.
import 'package:camera/camera.dart' hide CameraException;
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'camera_service.dart';

typedef ListCameras = Future<List<CameraDescription>> Function();
typedef CreateController = CameraController Function(
  CameraDescription camera,
  ResolutionPreset preset,
);

/// Real camera via Flutter's `camera` plugin — **Windows** (through
/// `camera_windows`, which must be a direct dependency: `camera` doesn't
/// include Windows) and **iPad** (`camera_avfoundation`).
///
/// Port of py-photobooth `controllers/camera_controller.py` (OpenCV).
/// Windows limitations (no focus/exposure/flash/orientation) don't matter:
/// the photobooth only needs preview + still capture.
///
/// Preview frames for hand gestures ([frames]) work on **iOS only**:
/// `camera_windows` has no frame stream.
class PluginCameraService extends CameraService {
  PluginCameraService({
    this.config = const CameraConfig(),
    super.warmUp,
    ListCameras? listCameras,
    CreateController? createController,
    bool? streamsFrames,
    bool? trustLensDirection,
  }) : _trustLensDirection = trustLensDirection ?? !Platform.isWindows,
       _listCameras = listCameras ?? availableCameras,
       _createController = createController ?? _defaultController,
       _streamsFrames = streamsFrames ?? Platform.isIOS;

  final CameraConfig config;
  final ListCameras _listCameras;
  final CreateController _createController;
  final bool _streamsFrames;
  final bool _trustLensDirection;
  CameraController? _controller;

  static CameraController _defaultController(
    CameraDescription camera,
    ResolutionPreset preset,
  ) => CameraController(
    camera,
    preset,
    enableAudio: false,
    // Single-plane BGRA frames for hand gestures (iOS). Ignored by
    // camera_windows, which has no frame stream.
    imageFormatGroup: ImageFormatGroup.bgra8888,
  );

  /// The device chosen when the camera started (null before that).
  CameraDescription? get camera => _controller?.description;

  /// Picks the camera with [CameraChoice.pick]: external first (USB
  /// webcams; a USB-C camera on an iPad), then [CameraConfig.facing], then
  /// built-in.
  static CameraDescription selectCamera(
    List<CameraDescription> cameras,
    CameraConfig config, {
    bool trustLensDirection = true,
  }) =>
      cameras[CameraChoice.pick(
        devicesFor(cameras, trustLensDirection: trustLensDirection),
        config,
      )];

  /// The plugin's cameras as [CameraDevice]s.
  ///
  /// With [trustLensDirection] (iPad), front/back lenses are built in and
  /// `external` is external. **`camera_windows` reports every camera as
  /// `front`**, USB webcams included, so on Windows the names decide
  /// ("Integrated Camera" → built-in, anything else → external).
  static List<CameraDevice> devicesFor(
    List<CameraDescription> cameras, {
    bool trustLensDirection = true,
  }) => [
    for (final c in cameras)
      CameraDevice(
        name: c.name,
        builtIn: !trustLensDirection
            ? null
            : c.lensDirection != CameraLensDirection.external,
        facing: !trustLensDirection
            ? CameraFacing.any
            : switch (c.lensDirection) {
                CameraLensDirection.front => CameraFacing.front,
                CameraLensDirection.back => CameraFacing.back,
                CameraLensDirection.external => CameraFacing.any,
              },
      ),
  ];

  /// The plugin works in presets, not exact sizes. Smallest preset that
  /// reaches [height]: 2160 → ultraHigh, 1080 → veryHigh (1920×1080),
  /// 720 → high, 480 → medium, else low.
  static ResolutionPreset presetFor(int height) {
    if (height > 1080) return ResolutionPreset.ultraHigh;
    if (height > 720) return ResolutionPreset.veryHigh;
    if (height > 480) return ResolutionPreset.high;
    if (height > 288) return ResolutionPreset.medium;
    return ResolutionPreset.low;
  }

  @override
  Future<void> openDevice() async {
    final cameras = await _listCameras();
    final devices = devicesFor(
      cameras,
      trustLensDirection: _trustLensDirection,
    );
    final chosen = CameraChoice.pick(devices, config);
    reportChoice(devices, chosen);
    final description = cameras[chosen];
    final controller = _createController(description, presetFor(config.height));
    try {
      await controller.initialize();
    } catch (_) {
      await controller.dispose();
      rethrow;
    }
    controller.addListener(_onControllerChanged);
    _controller = controller;
  }

  void _onControllerChanged() {
    final value = _controller?.value;
    if (value != null && value.hasError) {
      reportError(value.errorDescription ?? 'Camera error');
    }
  }

  @override
  Future<void> closeDevice() async {
    final controller = _controller;
    _controller = null;
    controller?.removeListener(_onControllerChanged);
    await controller?.dispose();
  }

  @override
  Future<CapturedPhoto> takePicture() async {
    final controller = _controller;
    if (controller == null) throw CameraException('Camera is not open');

    final file = await controller.takePicture();
    final bytes = await file.readAsBytes();
    // The plugin writes each shot to a temp file; delete it so repeated
    // sessions don't slowly fill the device (iPad storage especially).
    try {
      await File(file.path).delete();
    } catch (error) {
      debugPrint('PluginCameraService: could not delete ${file.path}: $error');
    }

    var ext = p.extension(file.name.isNotEmpty ? file.name : file.path);
    ext = ext.replaceFirst('.', '').toLowerCase();
    return CapturedPhoto(
      bytes,
      extension: switch (ext) {
        '' || 'jpeg' => 'jpg',
        _ => ext,
      },
    );
  }

  @override
  bool get supportsFrames => _streamsFrames;

  bool _loggedBadFormat = false;

  @override
  Future<void> startFrames(void Function(PreviewFrame frame) onFrame) async {
    final controller = _controller;
    if (controller == null) throw CameraException('Camera is not open');
    await controller.startImageStream((image) {
      final frame = frameFrom(image);
      if (frame != null) {
        onFrame(frame);
      } else if (!_loggedBadFormat) {
        _loggedBadFormat = true;
        debugPrint(
          'PluginCameraService: ignoring ${image.format.group.name} frames '
          '(${image.planes.length} planes); expected single-plane BGRA',
        );
      }
    });
  }

  @override
  Future<void> stopFrames() async {
    final controller = _controller;
    if (controller == null || !controller.value.isStreamingImages) return;
    await controller.stopImageStream();
  }

  /// The plugin's frame as a [PreviewFrame], or null unless it's
  /// single-plane BGRA (what the controller asks for).
  static PreviewFrame? frameFrom(CameraImage image) {
    if (image.format.group != ImageFormatGroup.bgra8888 ||
        image.planes.length != 1) {
      return null;
    }
    final plane = image.planes.single;
    return PreviewFrame(
      width: image.width,
      height: image.height,
      bytesPerRow: plane.bytesPerRow,
      bytes: plane.bytes,
    );
  }

  @override
  Widget buildPreview(BuildContext context) {
    final controller = _controller;
    return ColoredBox(
      color: Colors.black,
      child: controller == null || !controller.value.isInitialized
          ? const SizedBox.expand()
          // CameraPreview sizes itself with AspectRatio → contained and
          // centred, like Python's KeepAspectRatio.
          : Center(child: CameraPreview(controller)),
    );
  }

  @override
  void dispose() {
    closeDevice();
    super.dispose();
  }
}
