import 'dart:typed_data';

import 'package:camera_macos/camera_macos.dart' show PictureResolution;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_photobooth/services/camera/camera_service.dart';
import 'package:flutter_photobooth/services/camera/macos_camera_service.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeBackend implements MacCameraBackend {
  FakeBackend({this.ids = const ['facetime', 'usb'], this.failStart = false});

  final List<String> ids;
  final bool failStart;
  final List<String> calls = [];

  @override
  Future<List<({String id, String name})>> listVideoDevices() async => [
    for (final id in ids) (id: id, name: names[id] ?? id),
  ];

  /// Display names by id (default: the id itself).
  Map<String, String> names = const {};

  @override
  Future<({int textureId, Size size})> start(
    String deviceId,
    PictureResolution resolution,
  ) async {
    calls.add('start $deviceId ${resolution.name}');
    if (failStart) throw Exception('camera in use');
    return (textureId: 42, size: const Size(1920, 1080));
  }

  @override
  Future<Uint8List> takeJpeg(PictureResolution resolution) async {
    calls.add('take ${resolution.name}');
    return Uint8List.fromList([0xFF, 0xD8]);
  }

  void Function(PreviewFrame frame)? onFrame;

  @override
  Future<void> startFrames(void Function(PreviewFrame frame) onFrame) async {
    calls.add('frames on');
    this.onFrame = onFrame;
  }

  @override
  Future<void> stopFrames() async {
    calls.add('frames off');
    onFrame = null;
  }

  /// Sends one 2×1 BGRA frame, as the plugin would.
  void sendFrame() => onFrame?.call(
    PreviewFrame(width: 2, height: 1, bytesPerRow: 8, bytes: Uint8List(8)),
  );

  @override
  Future<void> destroy() async => calls.add('destroy');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  MacosCameraService build(FakeBackend backend, {int? index, String? name}) =>
      MacosCameraService(
        config: CameraConfig(index: index, name: name),
        warmUp: Duration.zero,
        backend: backend,
      );

  test('resolutionFor maps heights like the other camera service', () {
    expect(MacosCameraService.resolutionFor(2160), PictureResolution.ultraHigh);
    expect(MacosCameraService.resolutionFor(1080), PictureResolution.veryHigh);
    expect(MacosCameraService.resolutionFor(720), PictureResolution.high);
    expect(MacosCameraService.resolutionFor(540), PictureResolution.medium);
    expect(MacosCameraService.resolutionFor(480), PictureResolution.low);
  });

  test('starts the indexed device at 1080p', () async {
    final backend = FakeBackend();
    final camera = build(backend, index: 1);
    await camera.start();
    expect(camera.isReady, isTrue);
    expect(backend.calls, ['start usb veryHigh']);
    camera.dispose();
  });

  test('out-of-range index falls back to camera 0', () async {
    final backend = FakeBackend();
    final camera = build(backend, index: 5, name: 'nothing');
    await camera.start();
    expect(backend.calls, [
      'start usb veryHigh',
    ], reason: 'no match → automatic: the external camera');
    camera.dispose();
  });

  test('capture asks for JPEG and reports jpg', () async {
    final backend = FakeBackend();
    final camera = build(backend);
    await camera.start();
    final photo = await camera.capture();
    expect(photo.extension, 'jpg');
    expect(photo.bytes, [0xFF, 0xD8]);
    expect(backend.calls.last, 'take veryHigh');
    camera.dispose();
  });

  test('no cameras → CameraError', () async {
    final camera = build(FakeBackend(ids: const []));
    await camera.start();
    expect(camera.status.value, isA<CameraError>());
    camera.dispose();
  });

  test('start failure (camera in use) → CameraError', () async {
    final camera = build(FakeBackend(failStart: true));
    await camera.start();
    final status = camera.status.value;
    expect(status, isA<CameraError>());
    expect((status as CameraError).message, contains('camera in use'));
    camera.dispose();
  });

  test('stop destroys once; stopping again is a no-op', () async {
    final backend = FakeBackend();
    final camera = build(backend);
    await camera.start();
    await camera.stop();
    await camera.stop();
    expect(backend.calls.where((c) => c == 'destroy'), hasLength(1));
    camera.dispose();
  });

  testWidgets('preview: black before start, texture after', (tester) async {
    final camera = build(FakeBackend());
    Widget app() => MaterialApp(home: Builder(builder: camera.buildPreview));

    await tester.pumpWidget(app());
    expect(find.byType(Texture), findsNothing);

    await tester.runAsync(camera.start);
    await tester.pumpWidget(app());
    expect(tester.widget<Texture>(find.byType(Texture)).textureId, 42);
    expect(
      tester.widget<AspectRatio>(find.byType(AspectRatio)).aspectRatio,
      closeTo(16 / 9, 0.001),
    );
    camera.dispose();
  });

  group('choosing the camera (a sample device list)', () {
    FakeBackend mac({List<String> extra = const []}) =>
        FakeBackend(ids: ['facetime', 'sony', 'obs', ...extra])
          ..names = const {
            'facetime': 'FaceTime HD Camera (Built-in)',
            'sony': 'Sony Camera (Imaging Edge)',
            'obs': 'OBS Virtual Camera',
            'usb': 'Logitech BRIO',
          };

    test('FaceTime: Imaging Edge and OBS are ignored', () async {
      final backend = mac();
      final camera = build(backend);
      await camera.start();
      expect(backend.calls.first, 'start facetime veryHigh');
      expect(camera.deviceName, 'FaceTime HD Camera (Built-in)');
      camera.dispose();
    });

    test('a USB webcam is preferred', () async {
      final backend = mac(extra: ['usb']);
      final camera = build(backend);
      await camera.start();
      expect(backend.calls.first, 'start usb veryHigh');
      expect(camera.deviceName, 'Logitech BRIO');
      camera.dispose();
    });

    test('CAMERA_NAME=Sony still selects Imaging Edge', () async {
      final backend = mac(extra: ['usb']);
      final camera = build(backend, name: 'sony');
      await camera.start();
      expect(backend.calls.first, 'start sony veryHigh');
      camera.dispose();
    });
  });

  group('preview frames', () {
    test('supported on macOS', () {
      final camera = build(FakeBackend());
      expect(camera.supportsFrames, isTrue);
      camera.dispose();
    });

    test('stream only while listening, and cancel stops it', () async {
      final backend = FakeBackend();
      final camera = build(backend);
      await camera.start();
      final frames = camera.frames();
      expect(backend.calls, isNot(contains('frames on')), reason: 'lazy');

      final got = <PreviewFrame>[];
      final sub = frames.listen(got.add);
      await pumpEventQueue();
      expect(backend.calls.last, 'frames on');

      backend.sendFrame();
      backend.sendFrame();
      await pumpEventQueue();
      expect(got, hasLength(2));
      expect(got.first.bytesPerRow, 8);

      await sub.cancel();
      await pumpEventQueue();
      expect(backend.calls.last, 'frames off');
      camera.dispose();
    });

    test('waits for ready, pauses on stop, resumes on restart', () async {
      final backend = FakeBackend();
      final camera = build(backend);
      final got = <PreviewFrame>[];
      final sub = camera.frames().listen(got.add);
      await pumpEventQueue();
      expect(backend.calls, isNot(contains('frames on')));

      await camera.start();
      await pumpEventQueue();
      expect(backend.calls.last, 'frames on');

      await camera.stop();
      await pumpEventQueue();
      // The status leaves "ready" once the device has closed, so the stream
      // is stopped after destroy (stopFrames is safe on a closed device).
      expect(backend.calls, containsAllInOrder(['destroy', 'frames off']));

      await camera.start();
      await pumpEventQueue();
      expect(backend.calls.last, 'frames on');
      backend.sendFrame();
      await pumpEventQueue();
      expect(got, hasLength(1));

      await sub.cancel();
      camera.dispose();
    });

    test('a start failure is logged, not thrown', () async {
      final camera = MacosCameraService(
        warmUp: Duration.zero,
        backend: _FailingFrames(),
      );
      await camera.start();
      final sub = camera.frames().listen((_) {});
      await pumpEventQueue();
      expect(camera.isReady, isTrue);
      await sub.cancel();
      camera.dispose();
    });

    test('cancelling after dispose is safe', () async {
      final camera = build(FakeBackend());
      await camera.start();
      final sub = camera.frames().listen((_) {});
      await pumpEventQueue();
      camera.dispose();
      await expectLater(sub.cancel(), completes);
    });
  });
}

class _FailingFrames extends FakeBackend {
  @override
  Future<void> startFrames(void Function(PreviewFrame frame) onFrame) =>
      Future.error(Exception('stream refused'));
}
