import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import 'camera_service.dart';

/// What `GET /health` on the camera server said. [reached] = it answered
/// at all; [ok] = it has a camera.
typedef CaptureServerHealth = ({
  bool reached,
  bool ok,
  String? camera,
  String? error,
});

/// Client for the camera server (`py-capture-server` on a Mac with the camera
/// tethered over USB): `POST {server}/capture` takes a photo with the real
/// camera and answers with the JPEG.
class CaptureServer {
  CaptureServer({
    required this.server,
    this.connectTimeout = const Duration(seconds: 3),
    this.timeout = const Duration(seconds: 6),
  });

  /// e.g. `http://photobooth-mac.local:8767`.
  final Uri server;
  final Duration connectTimeout;

  /// Whole request: the camera takes ~1.5–2 s, plus the transfer.
  final Duration timeout;

  Uri _uri(String path) => server.replace(
    path: '${server.path.replaceAll(RegExp(r'/+$'), '')}/$path',
  );

  Uri get captureUri => _uri('capture');
  Uri get healthUri => _uri('health');

  /// Takes a photo. Throws [CameraException] with a specific message when the
  /// server can't be reached, answers with an error, or sends no JPEG.
  Future<CapturedPhoto> capture() async {
    final started = DateTime.now();
    final reply = await _send('POST', captureUri);
    final ms = DateTime.now().difference(started).inMilliseconds;
    if (reply.status < 200 || reply.status >= 300) {
      throw CameraException(
        'Camera server said ${reply.status}: ${_errorText(reply.body)}',
      );
    }
    if (!isJpeg(reply.body)) {
      throw CameraException('Camera server sent no JPEG');
    }
    debugPrint(
      'CaptureServer: photo, ${(reply.body.length / 1024).round()} KB '
      'in $ms ms',
    );
    return CapturedPhoto(reply.body, extension: 'jpg');
  }

  /// For the admin Test button. Never throws.
  Future<CaptureServerHealth> health() async {
    try {
      final reply = await _send('GET', healthUri);
      final json = jsonDecode(utf8.decode(reply.body, allowMalformed: true));
      if (json is! Map) {
        return (
          reached: true,
          ok: false,
          camera: null,
          error: 'Unexpected reply',
        );
      }
      final camera = json['camera'];
      final error = json['error'];
      return (
        reached: true,
        ok: json['ok'] == true,
        camera: camera is String ? camera : null,
        error: error is String ? error : null,
      );
    } on CameraException catch (e) {
      return (reached: false, ok: false, camera: null, error: e.message);
    } on FormatException {
      return (
        reached: true,
        ok: false,
        camera: null,
        error: 'Unexpected reply',
      );
    }
  }

  static bool isJpeg(Uint8List bytes) =>
      bytes.length > 3 && bytes[0] == 0xFF && bytes[1] == 0xD8;

  static String _errorText(Uint8List body) {
    final text = utf8.decode(body, allowMalformed: true).trim();
    try {
      final json = jsonDecode(text);
      final error = json is Map ? json['error'] : null;
      if (error is String) return error;
    } on FormatException {
      // not JSON: use the text
    }
    return text.isEmpty ? 'no details' : text;
  }

  Future<({int status, Uint8List body})> _send(String method, Uri uri) async {
    final client = HttpClient()..connectionTimeout = connectTimeout;
    try {
      return await () async {
        final request = await client.openUrl(method, uri);
        final response = await request.close();
        final builder = BytesBuilder(copy: false);
        await for (final chunk in response) {
          builder.add(chunk);
        }
        return (status: response.statusCode, body: builder.takeBytes());
      }().timeout(timeout);
    } on TimeoutException {
      throw CameraException('Camera server at $server did not answer in time');
    } on SocketException catch (e) {
      throw CameraException(
        'Camera server not reachable at $server (${e.message})',
      );
    } on HttpException catch (e) {
      throw CameraException('Camera server error: ${e.message}');
    } finally {
      client.close(force: true);
    }
  }
}

/// Takes the photo with the camera server, falling back to [camera]'s own
/// photo from the same moment: both are started at once, so a guest never
/// loses a photo when the server is down or slow. If that local photo fails
/// or takes longer than [localWait], a new one is taken. Throws
/// [CameraException] only when no photo can be had, never hangs.
Future<CapturedPhoto> captureWithFallback(
  CaptureServer server,
  CameraService camera, {
  Duration localWait = const Duration(seconds: 3),
}) async {
  Future<CapturedPhoto> local() => camera.capture().timeout(
    localWait,
    onTimeout: () => throw CameraException(
      'The preview camera gave no photo in ${localWait.inSeconds} s',
    ),
  );
  final early = local();
  // Kept from becoming an unhandled error while the remote one runs.
  early.ignore();
  try {
    return await server.capture();
  } catch (error) {
    debugPrint('Remote capture failed: $error — using the preview frame');
  }
  try {
    return await early;
  } catch (error) {
    debugPrint('Preview frame failed: $error — taking a new one');
  }
  return local();
}
