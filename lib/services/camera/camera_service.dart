import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// Which way the camera should face. On an iPad, camera 0 is usually the
/// back camera — a photobooth wants [front] (facing the guests).
enum CameraFacing { any, front, back }

/// Camera settings — py-photobooth's `.env` (`CAMERA_INDEX`, `CAMERA_WIDTH`,
/// `CAMERA_HEIGHT`), plus [facing]. Used by the real camera services.
class CameraConfig {
  const CameraConfig({
    this.name,
    this.index,
    this.width = 1920,
    this.height = 1080,
    this.facing = CameraFacing.any,
  });

  /// Use the first camera whose name contains this (case-insensitive),
  /// e.g. `Logitech`. Null or no match → the automatic choice
  /// ([CameraChoice.pick]).
  final String? name;

  /// Use the camera at this position in the system's list (Python's
  /// `CAMERA_INDEX`). Null or out of range → the automatic choice.
  final int? index;
  final int width;
  final int height;

  /// The fallback when there's no external camera: the first camera facing
  /// this way (iPad: [CameraFacing.front]).
  final CameraFacing facing;
}

/// How [CameraChoice.pick] ranks a device.
enum CameraKind {
  /// A camera plugged in (USB webcam, capture device): preferred.
  external,

  /// Built into the computer or tablet (FaceTime, "Integrated Camera").
  builtIn,

  /// Never chosen automatically ahead of a real camera (user's decision):
  /// webcam-driver and virtual cameras (see [CameraChoice]).
  ignored,
}

/// One camera as the platform lists it.
class CameraDevice {
  const CameraDevice({
    required this.name,
    this.builtIn,
    this.facing = CameraFacing.any,
  });

  final String name;

  /// What the platform reports, when it knows (the `camera` plugin's lens
  /// direction). Null → decided from [name].
  final bool? builtIn;

  /// Which way it faces, when the platform knows (iPad).
  final CameraFacing facing;

  CameraKind get kind => CameraChoice.kindOf(name, builtIn: builtIn);
}

/// Chooses the photobooth camera (user's decision: **external cameras
/// first**, driver and virtual cameras ignored). Pure, so it's tested
/// with made-up device lists.
abstract final class CameraChoice {
  static const _ignoredNames = ['imaging edge', 'virtual'];
  static const _builtInNames = [
    'built-in',
    'facetime',
    'integrated',
    'internal',
  ];

  /// Classifies a camera by [name] (and [builtIn] when the platform reports
  /// it). Ignored names win over everything.
  static CameraKind kindOf(String name, {bool? builtIn}) {
    final n = name.toLowerCase();
    if (_ignoredNames.any(n.contains)) return CameraKind.ignored;
    if (builtIn ?? _builtInNames.any(n.contains)) return CameraKind.builtIn;
    return CameraKind.external;
  }

  /// The index in [devices] to open. Order:
  /// 1. [CameraConfig.name] (case-insensitive substring), if set and found;
  /// 2. [CameraConfig.index], if set and in range;
  /// 3. the first external camera;
  /// 4. the first camera facing [CameraConfig.facing] (iPad: front), else
  ///    the first built-in one;
  /// 5. the first ignored one (only when nothing else exists);
  /// 6. 0.
  ///
  /// Throws [CameraException] when [devices] is empty.
  static int pick(List<CameraDevice> devices, CameraConfig config) {
    if (devices.isEmpty) throw CameraException('No camera found');
    int? first(bool Function(CameraDevice d) test) {
      for (var i = 0; i < devices.length; i++) {
        if (test(devices[i])) return i;
      }
      return null;
    }

    final name = config.name?.trim().toLowerCase();
    if (name != null && name.isNotEmpty) {
      final byName = first((d) => d.name.toLowerCase().contains(name));
      if (byName != null) return byName;
      debugPrint('Camera: no camera named "${config.name}"; choosing one');
    }
    final index = config.index;
    if (index != null && index >= 0 && index < devices.length) return index;

    return first((d) => d.kind == CameraKind.external) ??
        (config.facing == CameraFacing.any
            ? null
            : first(
                (d) =>
                    d.kind != CameraKind.ignored && d.facing == config.facing,
              )) ??
        first((d) => d.kind == CameraKind.builtIn) ??
        first((d) => d.kind == CameraKind.ignored) ??
        0;
  }

  /// One log line: every device with its kind, and the chosen one.
  static String describe(List<CameraDevice> devices, int chosen) {
    final list = [
      for (var i = 0; i < devices.length; i++)
        '$i ${devices[i].name} [${devices[i].kind.name}]',
    ].join(' · ');
    return 'Camera: $list → using $chosen ${devices[chosen].name}';
  }
}

sealed class CameraStatus {
  const CameraStatus();
}

class CameraIdle extends CameraStatus {
  const CameraIdle();
}

/// Opening the device, then warming up (hiding the startup logo).
class CameraStarting extends CameraStatus {
  const CameraStarting();
}

class CameraReady extends CameraStatus {
  const CameraReady();
}

class CameraError extends CameraStatus {
  const CameraError(this.message);
  final String message;
}

class CameraException implements Exception {
  CameraException(this.message);
  final String message;

  @override
  String toString() => 'CameraException: $message';
}

/// A captured photo, exactly as the camera produced it (not mirrored).
class CapturedPhoto {
  const CapturedPhoto(this.bytes, {required this.extension});

  final Uint8List bytes;

  /// File extension matching [bytes], e.g. `jpg` or `png`.
  final String extension;
}

/// Byte order of a [PreviewFrame]'s 4-byte pixels.
enum PixelOrder {
  /// B, G, R, A (iOS `camera` plugin with `bgra8888`).
  bgra,

  /// A, R, G, B (`camera_macos`: it redraws each frame into an alpha-first
  /// `NSBitmapImageRep`; checked by converting a pure-red pixel).
  argb,
}

/// One live preview frame for hand-gesture detection: 4 bytes per pixel in
/// [order], not mirrored. Rows are [bytesPerRow] apart, which may be more
/// than `width * 4` (row padding).
class PreviewFrame {
  const PreviewFrame({
    required this.width,
    required this.height,
    required this.bytesPerRow,
    required this.bytes,
    this.order = PixelOrder.bgra,
  });

  final int width;
  final int height;
  final int bytesPerRow;
  final Uint8List bytes;
  final PixelOrder order;
}

/// The photobooth camera. Port of py-photobooth
/// `controllers/camera_controller.py`.
///
/// - [start] once at app launch; [stop] on shutdown (Python never stopped
///   between guests).
/// - [status] becomes [CameraReady] only after [warmUp] — Python skipped the
///   first 90 frames (~3 s at 30 fps) to hide the webcam's startup logo.
/// - [buildPreview] and [capture] are **not mirrored**; the camera screen
///   mirrors the preview, as Python did.
abstract class CameraService {
  CameraService({this.warmUp = const Duration(seconds: 3)});

  /// Delay after the device opens before reporting ready.
  final Duration warmUp;

  final ValueNotifier<CameraStatus> _status = ValueNotifier(const CameraIdle());

  ValueListenable<CameraStatus> get status => _status;
  bool get isReady => _status.value is CameraReady;

  int _generation = 0;
  bool _disposed = false;
  String? _deviceName;

  /// The name of the camera that was opened (null before [start]). Shown
  /// on the camera screen in debug builds.
  String? get deviceName => _deviceName;

  /// For subclasses: records which device was chosen and logs the choice
  /// (in release builds too, so a kiosk run shows it).
  @protected
  void reportChoice(List<CameraDevice> devices, int chosen) {
    _deviceName = devices[chosen].name;
    debugPrint(CameraChoice.describe(devices, chosen));
  }

  /// Status changes are ignored after [dispose] (e.g. a stop() still
  /// finishing during app shutdown).
  void _set(CameraStatus status) {
    if (!_disposed) _status.value = status;
  }

  /// Opens the device, waits [warmUp], then reports ready. Errors are
  /// reported through [status], never thrown. Safe to call when started.
  Future<void> start() async {
    if (_disposed || _status.value is CameraStarting || isReady) return;
    final generation = ++_generation;
    _set(const CameraStarting());
    try {
      await openDevice();
      await Future<void>.delayed(warmUp);
      if (generation == _generation) _set(const CameraReady());
    } catch (error) {
      if (generation == _generation) _set(CameraError('$error'));
    }
  }

  Future<void> stop() async {
    _generation++;
    try {
      await closeDevice();
    } finally {
      _set(const CameraIdle());
    }
  }

  /// Takes a photo. Throws [CameraException] if not ready or it fails.
  Future<CapturedPhoto> capture() async {
    if (!isReady) throw CameraException('Camera is not ready');
    try {
      return await takePicture();
    } on CameraException {
      rethrow;
    } catch (error) {
      throw CameraException('$error');
    }
  }

  /// Live preview filling its parent (not mirrored).
  Widget buildPreview(BuildContext context);

  /// Whether [frames] works on this camera. False on Windows:
  /// `camera_windows` has no frame stream.
  bool get supportsFrames => false;

  /// Live preview frames, for hand-gesture detection. They flow only while
  /// the stream has a listener **and** the camera is ready. They pause while
  /// the camera is starting or has failed, and resume when it's ready again.
  /// Cancelling the subscription stops the native stream.
  ///
  /// Frames arrive at the camera's rate (up to 30 fps), so consumers should
  /// drop frames while busy rather than queue them. Stream failures are
  /// logged, never thrown.
  ///
  /// Throws [UnsupportedError] when [supportsFrames] is false.
  Stream<PreviewFrame> frames() {
    if (!supportsFrames) {
      throw UnsupportedError('This camera does not stream preview frames');
    }
    final controller = StreamController<PreviewFrame>();
    var listening = false;
    var streaming = false;

    void onFrame(PreviewFrame frame) {
      if (listening && streaming) controller.add(frame);
    }

    void update() {
      final want = listening && !_disposed && isReady;
      if (want && !streaming) {
        streaming = true;
        debugPrint('CameraService: preview frames on');
        startFrames(onFrame).catchError((Object error) {
          streaming = false;
          debugPrint('CameraService: starting frames failed: $error');
        });
      } else if (!want && streaming) {
        streaming = false;
        debugPrint('CameraService: preview frames off');
        stopFrames().catchError((Object error) {
          debugPrint('CameraService: stopping frames failed: $error');
        });
      }
    }

    controller
      ..onListen = () {
        listening = true;
        if (!_disposed) _status.addListener(update);
        update();
      }
      ..onCancel = () {
        listening = false;
        if (!_disposed) _status.removeListener(update);
        update();
      };
    return controller.stream;
  }

  /// For subclasses with [supportsFrames]: start the native frame stream,
  /// calling [onFrame] for each frame. Only called while ready.
  @protected
  Future<void> startFrames(void Function(PreviewFrame frame) onFrame) =>
      throw UnsupportedError('This camera does not stream preview frames');

  /// For subclasses with [supportsFrames]: stop the native frame stream.
  /// Must be safe to call after the device has closed.
  @protected
  Future<void> stopFrames() async {}

  /// For subclasses: the device failed after starting (e.g. webcam
  /// unplugged). Moves [status] to [CameraError].
  @protected
  void reportError(String message) {
    _generation++;
    _set(CameraError(message));
  }

  @protected
  Future<void> openDevice();

  @protected
  Future<void> closeDevice();

  @protected
  Future<CapturedPhoto> takePicture();

  @mustCallSuper
  void dispose() {
    _generation++;
    _disposed = true;
    _status.dispose();
  }
}
