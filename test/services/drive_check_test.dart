import 'dart:convert';
import 'dart:io';

import 'package:flutter_photobooth/services/drive_upload_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// The admin Test button's check against a real local server that answers
/// like py-drive-uploader: the key is checked first, then the file name.
void main() {
  late HttpServer server;
  late List<String> requests;
  const key = 'secret';

  setUp(() async {
    requests = [];
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      requests.add('${req.method} ${req.uri.path} ${req.uri.query}');
      await req.drain<void>();
      final ok = req.headers.value('X-Api-Key') == key;
      req.response.statusCode = ok ? 400 : 401;
      req.response.write(
        jsonEncode({'error': ok ? 'missing or invalid ?name=' : 'bad api key'}),
      );
      await req.response.close();
    });
  });
  tearDown(() => server.close(force: true));

  NetworkDriveUploadService drive(String? apiKey) => NetworkDriveUploadService(
    server: Uri.parse('http://127.0.0.1:${server.port}'),
    apiKey: apiKey,
  );

  test('right key → fine, and nothing named is uploaded', () async {
    expect(await drive(key).check(), isNull);
    expect(requests, ['POST /upload ']);
  });

  test('wrong or missing key → refused', () async {
    expect(await drive('nope').check(), contains('refused the API key'));
    expect(await drive(null).check(), contains('refused the API key'));
  });

  test('server not running → not reachable', () async {
    final d = drive(key);
    await server.close(force: true);
    expect(await d.check(), contains('not reachable'));
  });
}
