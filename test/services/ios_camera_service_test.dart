import 'package:flutter/services.dart';
import 'package:flutter_photobooth/services/camera/camera_service.dart';
import 'package:flutter_photobooth/services/camera/ios_camera_service.dart';
import 'package:flutter_test/flutter_test.dart';

const front = (
  id: 'front-id',
  name: 'Front Camera',
  facing: CameraFacing.front,
  external: false,
);
const back = (
  id: 'back-id',
  name: 'Back Camera',
  facing: CameraFacing.back,
  external: false,
);
const webcam = (
  id: 'usb-id',
  name: 'Logitech BRIO',
  facing: CameraFacing.any,
  external: true,
);

class FakeBackend implements IosCameraBackend {
  FakeBackend(this.devices);

  final List<IosCameraInfo> devices;
  final calls = <String>[];
  void Function(String message)? errorCallback;
  void Function(PreviewFrame frame)? onFrame;

  @override
  set onError(void Function(String message)? callback) =>
      errorCallback = callback;

  @override
  Future<List<IosCameraInfo>> listDevices() async => devices;

  @override
  Future<({int textureId, Size size})> start(
    String id, {
    required int height,
  }) async {
    calls.add('start $id $height');
    return (textureId: 7, size: const Size(1920, 1080));
  }

  @override
  Future<Uint8List> takeJpeg() async {
    calls.add('take');
    return Uint8List.fromList([0xFF, 0xD8]);
  }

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

  @override
  Future<void> stop() async => calls.add('stop');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  IosCameraService build(FakeBackend backend, {String? name}) =>
      IosCameraService(
        config: CameraConfig(name: name, facing: CameraFacing.front),
        warmUp: Duration.zero,
        backend: backend,
      );

  test('a USB webcam is chosen over the built-in cameras', () async {
    final backend = FakeBackend([back, front, webcam]);
    final camera = build(backend);
    await camera.start();
    expect(camera.isReady, isTrue);
    expect(backend.calls, ['start usb-id 1080']);
    expect(camera.deviceName, 'Logitech BRIO');
    camera.dispose();
  });

  test('no webcam → the front camera (facing the guests)', () async {
    final backend = FakeBackend([back, front]);
    final camera = build(backend);
    await camera.start();
    expect(backend.calls, ['start front-id 1080']);
    camera.dispose();
  });

  test('CAMERA_NAME wins', () async {
    final backend = FakeBackend([webcam, back, front]);
    final camera = build(backend, name: 'back');
    await camera.start();
    expect(backend.calls, ['start back-id 1080']);
    camera.dispose();
  });

  test('no cameras → "No camera found", nothing started', () async {
    final backend = FakeBackend([]);
    final camera = build(backend);
    await camera.start();
    final status = camera.status.value;
    expect(status, isA<CameraError>());
    expect((status as CameraError).message, contains('No camera found'));
    expect(backend.calls, isEmpty);
    camera.dispose();
  });

  test('capture returns the JPEG', () async {
    final backend = FakeBackend([webcam]);
    final camera = build(backend);
    await camera.start();
    final photo = await camera.capture();
    expect(photo.extension, 'jpg');
    expect(photo.bytes, [0xFF, 0xD8]);
    camera.dispose();
  });

  test('frames flow as BGRA while listened to, and stop', () async {
    final backend = FakeBackend([webcam]);
    final camera = build(backend);
    await camera.start();
    final frames = <PreviewFrame>[];
    final sub = camera.frames().listen(frames.add);
    await Future<void>.delayed(Duration.zero);
    backend.onFrame!(
      PreviewFrame(width: 2, height: 1, bytesPerRow: 8, bytes: Uint8List(8)),
    );
    await Future<void>.delayed(Duration.zero); // the stream delivers async
    expect(frames.single.order, PixelOrder.bgra);
    await sub.cancel();
    await Future<void>.delayed(Duration.zero);
    expect(backend.calls, ['start usb-id 1080', 'frames on', 'frames off']);
    camera.dispose();
  });

  test('unplugged while running → CameraError', () async {
    final backend = FakeBackend([webcam]);
    final camera = build(backend);
    await camera.start();
    backend.errorCallback!('Camera disconnected');
    expect(camera.status.value, isA<CameraError>());
    camera.dispose();
    expect(backend.errorCallback, isNull, reason: 'dispose unhooks it');
  });

  test('stop closes the native camera', () async {
    final backend = FakeBackend([webcam]);
    final camera = build(backend);
    await camera.start();
    await camera.stop();
    expect(backend.calls.last, 'stop');
    expect(camera.status.value, isA<CameraIdle>());
    camera.dispose();
  });

  group('ChannelIosCameraBackend', () {
    const channel = MethodChannel('photobooth/camera');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    late List<MethodCall> calls;

    setUp(() {
      calls = [];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        switch (call.method) {
          case 'list':
            return [
              {'id': 'a', 'name': 'Front Camera', 'kind': 'front'},
              {'id': 'b', 'name': 'USB Camera', 'kind': 'external'},
            ];
          case 'start':
            return {'textureId': 3, 'width': 1280, 'height': 720};
          case 'takePicture':
            throw PlatformException(code: 'capture', message: 'No image');
        }
        return null;
      });
    });
    tearDown(() => messenger.setMockMethodCallHandler(channel, null));

    test('list and start', () async {
      final backend = ChannelIosCameraBackend();
      final devices = await backend.listDevices();
      expect(devices.map((d) => (d.name, d.facing, d.external)), [
        ('Front Camera', CameraFacing.front, false),
        ('USB Camera', CameraFacing.any, true),
      ]);
      final started = await backend.start('b', height: 1080);
      expect(started.textureId, 3);
      expect(started.size, const Size(1280, 720));
      expect(calls[1].arguments, {'id': 'b', 'height': 1080});
    });

    test('a native error becomes a CameraException', () async {
      await expectLater(
        ChannelIosCameraBackend().takeJpeg(),
        throwsA(
          isA<CameraException>().having(
            (e) => e.message,
            'message',
            'No image',
          ),
        ),
      );
    });

    test('native "error" calls reach onError', () async {
      final errors = <String>[];
      ChannelIosCameraBackend().onError = errors.add;
      await messenger.handlePlatformMessage(
        'photobooth/camera',
        const StandardMethodCodec().encodeMethodCall(
          const MethodCall('error', 'Camera disconnected'),
        ),
        (_) {},
      );
      expect(errors, ['Camera disconnected']);
    });

    test('frameFrom reads the native frame map', () {
      final frame = ChannelIosCameraBackend.frameFrom({
        'width': 2,
        'height': 1,
        'bytesPerRow': 8,
        'bytes': Uint8List(8),
      })!;
      expect((frame.width, frame.height, frame.bytesPerRow), (2, 1, 8));
      expect(ChannelIosCameraBackend.frameFrom('nope'), isNull);
    });
  });
}
