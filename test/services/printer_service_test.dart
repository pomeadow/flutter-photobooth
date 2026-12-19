import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_photobooth/services/printer_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// Minimal valid PNG header: signature + IHDR with [w]×[h], plus filler.
Uint8List fakePng(int w, int h) {
  final bytes = BytesBuilder()
    ..add([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
    ..add([0, 0, 0, 13, 0x49, 0x48, 0x44, 0x52]);
  final size = ByteData(8)
    ..setUint32(0, w)
    ..setUint32(4, h);
  bytes
    ..add(size.buffer.asUint8List())
    ..add(List.filled(100, 7));
  return bytes.takeBytes();
}

/// One request as the print server saw it.
typedef Received = ({
  String method,
  String path,
  Map<String, String> query,
  String? contentType,
  String? boundary,
  Uint8List body,
});

/// One multipart/form-data field: its headers and raw value bytes.
typedef FormPart = ({String headers, Uint8List value});

/// Splits a multipart/form-data [body] into fields by name (latin1 keeps
/// every byte, so binary file data survives).
Map<String, FormPart> parseForm(Uint8List body, String boundary) {
  final text = latin1.decode(body);
  final parts = text.split('--$boundary');
  expect(parts.last, '--\r\n', reason: 'closing boundary');
  final fields = <String, FormPart>{};
  for (final part in parts.sublist(1, parts.length - 1)) {
    expect(part, startsWith('\r\n'));
    expect(part, endsWith('\r\n'));
    final content = part.substring(2, part.length - 2);
    final split = content.indexOf('\r\n\r\n');
    final headers = content.substring(0, split);
    final name = RegExp(r'name="([^"]+)"').firstMatch(headers)!.group(1)!;
    fields[name] = (
      headers: headers,
      value: Uint8List.fromList(latin1.encode(content.substring(split + 4))),
    );
  }
  return fields;
}

void main() {
  group('rules', () {
    test('pngSize reads the header without decoding', () {
      final size = PrinterService.pngSize(fakePng(1800, 1200));
      expect([size.width, size.height], [1800, 1200]);
      expect(
        () => PrinterService.pngSize(Uint8List(30)),
        throwsA(isA<PrinterException>()),
      );
    });
  });

  test('MockPrinterService records copies', () async {
    final mock = MockPrinterService();
    await mock.printSheet(fakePng(1800, 1200), prints: 4, name: 'Ann');
    expect(mock.jobs.single.copies, 4);
    expect(mock.names, ['Ann']);
  });

  group('MockPrinterService saving', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('mock_print_'));
    tearDown(() => dir.deleteSync(recursive: true));

    test(
      'saves each sheet as mock_print_<time>.png, never overwriting',
      () async {
        final mock = MockPrinterService(saveInto: () => dir);
        final png = fakePng(1200, 1800);
        await mock.printSheet(
          png,
          prints: 1,
          jobName: 'final_composite_20261218_101500',
        );
        await mock.printSheet(
          png,
          prints: 1,
          jobName: 'final_composite_20261218_101500',
        );
        final names =
            dir.listSync().map((f) => f.uri.pathSegments.last).toList()..sort();
        expect(names, [
          'mock_print_20261218_101500.png',
          'mock_print_20261218_101500_2.png',
        ]);
        expect(
          File('${dir.path}/mock_print_20261218_101500.png').readAsBytesSync(),
          png,
        );
      },
    );

    test(
      'no folder (no session) → nothing saved, the print still works',
      () async {
        final mock = MockPrinterService(saveInto: () => null);
        await mock.printSheet(fakePng(1200, 1800), prints: 1);
        expect(mock.jobs, hasLength(1));
      },
    );

    test('a failed save never fails the print', () async {
      final gone = Directory('${dir.path}/missing');
      final mock = MockPrinterService(saveInto: () => gone);
      final result = await mock.printSheet(fakePng(1200, 1800), prints: 2);
      expect(result.copies, 2);
      expect(gone.existsSync(), isFalse);
    });
  });

  group('NetworkPrinterService (real local HTTP server)', () {
    late HttpServer server;
    late List<Received> received;
    late Future<void> Function(HttpRequest) respond;

    setUp(() async {
      received = [];
      respond = (req) async {
        req.response.write('queued');
        await req.response.close();
      };
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        final body = BytesBuilder();
        await for (final chunk in req) {
          body.add(chunk);
        }
        received.add((
          method: req.method,
          path: req.uri.path,
          query: req.uri.queryParameters,
          contentType: req.headers.contentType?.mimeType,
          boundary: req.headers.contentType?.parameters['boundary'],
          body: body.takeBytes(),
        ));
        await respond(req);
      });
    });
    tearDown(() => server.close(force: true));

    Uri base([String path = '']) =>
        Uri.parse('http://127.0.0.1:${server.port}$path');

    test(
      'POST /print as a form: file = the PNG as-is, copies = prints',
      () async {
        // Same request as: curl -X POST …/print -F "file=@…" -F "copies=3"
        final png = fakePng(1800, 1200);
        final result = await NetworkPrinterService(server: base()).printSheet(
          png,
          prints: 3,
          jobName: 'final_composite_20261121_101500',
        );

        final req = received.single;
        expect(req.method, 'POST');
        expect(req.path, '/print');
        expect(req.query, isEmpty);
        expect(req.contentType, 'multipart/form-data');
        final form = parseForm(req.body, req.boundary!);
        expect(form.keys, unorderedEquals(['file', 'copies']));
        expect(utf8.decode(form['copies']!.value), '3');
        expect(
          form['file']!.headers,
          allOf(
            contains('filename="final_composite_20261121_101500.png"'),
            contains('Content-Type: image/png'),
          ),
        );
        expect(
          form['file']!.value,
          png,
          reason: 'sent untouched (no rotation)',
        );
        expect(result.copies, 3);
        expect(result.serverReply, 'queued');
      },
    );

    test('the guest name goes in a "name" field (UTF-8, one line)', () async {
      await NetworkPrinterService(server: base())
          .printSheet(fakePng(10, 10), prints: 1, name: 'Zoë\nO\'Neil ');
      final req = received.single;
      final form = parseForm(req.body, req.boundary!);
      expect(form.keys, unorderedEquals(['file', 'copies', 'name']));
      expect(utf8.decode(form['name']!.value), "Zoë O'Neil");
    });

    test('an empty name is left out', () async {
      await NetworkPrinterService(server: base())
          .printSheet(fakePng(10, 10), prints: 1, name: '  ');
      final form = parseForm(received.single.body, received.single.boundary!);
      expect(form.keys, unorderedEquals(['file', 'copies']));
    });

    test(
      'server URL with a path / trailing slash still hits …/print',
      () async {
        await NetworkPrinterService(server: base('/booth/'))
            .printSheet(fakePng(10, 10), prints: 2);
        expect(received.single.path, '/booth/print');
      },
    );

    test('server error → PrinterException with its message', () async {
      respond = (req) async {
        req.response
          ..statusCode = 503
          ..write('No SELPHY printers found');
        await req.response.close();
      };
      await expectLater(
        NetworkPrinterService(server: base())
            .printSheet(fakePng(10, 10), prints: 2),
        throwsA(
          isA<PrinterException>().having(
            (e) => e.message,
            'message',
            allOf(contains('503'), contains('No SELPHY printers found')),
          ),
        ),
      );
    });

    test('server not running → "not reachable"', () async {
      final port = server.port;
      await server.close(force: true);
      await expectLater(
        NetworkPrinterService(server: Uri.parse('http://127.0.0.1:$port'))
            .printSheet(fakePng(10, 10), prints: 2),
        throwsA(
          isA<PrinterException>().having(
            (e) => e.message,
            'message',
            contains('not reachable'),
          ),
        ),
      );
    });

    test('server never answers → timeout PrinterException', () async {
      respond = (_) => Completer<void>().future; // hang
      await expectLater(
        NetworkPrinterService(
          server: base(),
          timeout: const Duration(milliseconds: 300),
        ).printSheet(fakePng(10, 10), prints: 2),
        throwsA(
          isA<PrinterException>().having(
            (e) => e.message,
            'message',
            contains('did not answer'),
          ),
        ),
      );
    });

    test('non-PNG is rejected before any network call', () async {
      await expectLater(
        NetworkPrinterService(server: base())
            .printSheet(Uint8List(50), prints: 2),
        throwsA(isA<PrinterException>()),
      );
      expect(received, isEmpty);
    });
  });
}
