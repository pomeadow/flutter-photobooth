import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_photobooth/services/camera/camera_service.dart';
import 'package:flutter_photobooth/services/camera/capture_server.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final jpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3, 0xFF, 0xD9]);

/// Instant local camera; [fail] makes every capture throw.
class LocalCamera extends CameraService {
  LocalCamera({this.fail = false, this.hangFirst = false})
    : super(warmUp: Duration.zero);
  final bool fail;

  /// The first capture never completes.
  final bool hangFirst;
  int shots = 0;

  @override
  Future<void> openDevice() async {}
  @override
  Future<void> closeDevice() async {}
  @override
  Future<CapturedPhoto> takePicture() async {
    shots++;
    if (hangFirst && shots == 1) return Completer<CapturedPhoto>().future;
    if (fail) throw Exception('no frame');
    return CapturedPhoto(Uint8List.fromList([shots]), extension: 'jpg');
  }

  @override
  Widget buildPreview(BuildContext context) => const SizedBox();
}

void main() {
  late HttpServer server;
  late List<String> requests;
  late Future<void> Function(HttpRequest) respond;

  setUp(() async {
    requests = [];
    respond = (req) async {
      req.response.headers.contentType = ContentType('image', 'jpeg');
      req.response.add(jpeg);
      await req.response.close();
    };
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      requests.add('${req.method} ${req.uri.path}');
      await respond(req);
    });
  });
  tearDown(() => server.close(force: true));

  CaptureServer client({Duration timeout = const Duration(seconds: 2)}) =>
      CaptureServer(
        server: Uri.parse('http://127.0.0.1:${server.port}'),
        timeout: timeout,
      );

  void replyJson(int status, Object body) => respond = (req) async {
    req.response.statusCode = status;
    req.response.write(jsonEncode(body));
    await req.response.close();
  };

  Matcher cameraError(String text) => throwsA(
    isA<CameraException>().having((e) => e.message, 'message', contains(text)),
  );

  group('capture', () {
    test('POST /capture → the JPEG', () async {
      final photo = await client().capture();
      expect(requests, ['POST /capture']);
      expect(photo.bytes, jpeg);
      expect(photo.extension, 'jpg');
    });

    test('server error → its message', () async {
      replyJson(503, {'error': 'No camera found'});
      await expectLater(client().capture(), cameraError('No camera found'));
    });

    test('a reply that is not a JPEG is rejected', () async {
      respond = (req) async {
        req.response.write('hello');
        await req.response.close();
      };
      await expectLater(client().capture(), cameraError('no JPEG'));
    });

    test('server not running → not reachable', () async {
      final c = client();
      await server.close(force: true);
      await expectLater(c.capture(), cameraError('not reachable'));
    });

    test('no answer → timeout', () async {
      respond = (_) => Completer<void>().future;
      await expectLater(
        client(timeout: const Duration(milliseconds: 300)).capture(),
        cameraError('did not answer'),
      );
    });
  });

  group('health', () {
    test('camera ready', () async {
      replyJson(200, {'ok': true, 'camera': 'Sony ILCE-6400', 'error': null});
      final health = await client().health();
      expect(requests, ['GET /health']);
      expect(health.reached, isTrue);
      expect(health.ok, isTrue);
      expect(health.camera, 'Sony ILCE-6400');
    });

    test('answered without a camera', () async {
      replyJson(200, {'ok': false, 'camera': null, 'error': 'No camera found'});
      final health = await client().health();
      expect(
        (health.reached, health.ok, health.error),
        (true, false, 'No camera found'),
      );
    });

    test('not reachable never throws', () async {
      final c = client();
      await server.close(force: true);
      final health = await c.health();
      expect((health.reached, health.ok), (false, false));
      expect(health.error, contains('not reachable'));
    });
  });

  group('captureWithFallback', () {
    late LocalCamera camera;

    Future<void> ready(LocalCamera c) async {
      camera = c;
      await camera.start();
      expect(camera.isReady, isTrue);
    }

    test('server OK → the server photo', () async {
      await ready(LocalCamera());
      final photo = await captureWithFallback(client(), camera);
      expect(photo.bytes, jpeg);
      expect(camera.shots, 1, reason: 'the fallback is taken at the same time');
    });

    test('server fails → the local photo from the same moment', () async {
      await ready(LocalCamera());
      replyJson(503, {'error': 'busy'});
      final photo = await captureWithFallback(client(), camera);
      expect(photo.bytes, [1]);
    });

    test('a local photo that never comes → a new one, no hang', () async {
      await ready(LocalCamera(hangFirst: true));
      replyJson(503, {'error': 'busy'});
      final photo = await captureWithFallback(
        client(),
        camera,
        localWait: const Duration(milliseconds: 200),
      );
      expect(photo.bytes, [2], reason: 'the second shot');
    });

    test('both fail → CameraException', () async {
      await ready(LocalCamera(fail: true));
      replyJson(503, {'error': 'busy'});
      await expectLater(
        captureWithFallback(client(), camera),
        throwsA(isA<CameraException>()),
      );
    });

    test(
      'server OK and the local photo fails → still the server photo',
      () async {
        await ready(LocalCamera(fail: true));
        final photo = await captureWithFallback(client(), camera);
        expect(photo.bytes, jpeg);
      },
    );
  });
}
