import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

class PrinterException implements Exception {
  PrinterException(this.message);
  final String message;

  @override
  String toString() => 'PrinterException: $message';
}

/// What happened to one Print press.
class PrintResult {
  const PrintResult({required this.copies, this.serverReply});

  /// Sheets requested (= prints: each print is one whole 4×6 sheet).
  final int copies;

  /// The print server's reply, if any.
  final String? serverReply;

  @override
  String toString() => 'PrintResult($copies copies)';
}

/// Hands a finished sheet to whatever prints it.
///
/// **Printing itself is not part of this app.** The user's separate printer
/// code (python_parallel_print) owns the Canon SELPHY CP1500 queue: it
/// rotates landscape sheets to portrait and shares copies round-robin across
/// all connected printers. This app only sends it the sheet and a copy count.
abstract class PrinterService {
  /// Sends [sheetPng] (a 300-DPI composite, as composed — not rotated) for
  /// [prints] copies of the whole sheet, with the guest's [name] (typed on
  /// the print screen). Throws [PrinterException] on failure.
  Future<PrintResult> printSheet(
    Uint8List sheetPng, {
    required int prints,
    String jobName = 'Photobooth',
    String? name,
  });

  /// Width and height from a PNG header, without decoding.
  static ({int width, int height}) pngSize(Uint8List png) {
    const signature = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
    if (png.length < 24 ||
        !List.generate(8, (i) => png[i] == signature[i]).every((ok) => ok)) {
      throw PrinterException('Not a PNG');
    }
    final view = ByteData.sublistView(png);
    return (width: view.getUint32(16), height: view.getUint32(20));
  }
}

/// Logs instead of printing — Python's `MockPrinter`. The default until a
/// print server is configured. [jobs] records every call.
///
/// With [saveInto], each sheet it receives is also written as
/// `mock_print_<time>.png` into that folder (the shell passes the current
/// session's), so you can see exactly what a real printer would get — e.g.
/// a frame's print version, which isn't saved anywhere else. A failed save
/// is only logged: the mock never fails a print.
class MockPrinterService implements PrinterService {
  MockPrinterService({this.saveInto});

  /// Where to save each received sheet; null (or returning null) = don't.
  final Directory? Function()? saveInto;

  /// File-name prefix of saved sheets; `SessionService.listPhotos` skips it.
  static const filePrefix = 'mock_print_';

  final List<PrintResult> jobs = [];

  /// The guest name sent with each job in [jobs].
  final List<String?> names = [];

  /// The PNG sent with each job in [jobs].
  final List<Uint8List> pngs = [];

  @override
  Future<PrintResult> printSheet(
    Uint8List sheetPng, {
    required int prints,
    String jobName = 'Photobooth',
    String? name,
  }) async {
    final size = PrinterService.pngSize(sheetPng);
    final result = PrintResult(copies: prints);
    jobs.add(result);
    names.add(name);
    pngs.add(sheetPng);
    final saved = await _save(sheetPng, jobName);
    debugPrint(
      'MOCK PRINT "$jobName": ${size.width}×${size.height}, '
      '$prints sheet(s)${name == null ? '' : ', name "$name"'}'
      '${saved == null ? '' : ' → ${saved.path}'}',
    );
    return result;
  }

  /// `mock_print_<job without "final_composite_">.png` in [saveInto], never
  /// overwriting; null if not saved.
  Future<File?> _save(Uint8List png, String jobName) async {
    final folder = saveInto?.call();
    if (folder == null) return null;
    try {
      final stem = '$filePrefix${jobName.replaceFirst('final_composite_', '')}';
      var file = File('${folder.path}${Platform.pathSeparator}$stem.png');
      for (var n = 2; await file.exists(); n++) {
        file = File('${folder.path}${Platform.pathSeparator}${stem}_$n.png');
      }
      return await file.writeAsBytes(png, flush: true);
    } catch (error) {
      debugPrint('MockPrinterService: could not save the sheet: $error');
      return null;
    }
  }
}

/// Sends the sheet to the user's separate print server over HTTP, so any
/// booth device (Mac, Windows, iPad) can print through one print PC — or the
/// same machine via `localhost`.
///
/// Contract (the print server's own; see README → "Print server"), the same
/// request as
/// `curl -X POST {server}/print -F "file=@sheet.png" -F "copies=2" -F "name=Alice"`:
/// ```
/// POST {server}/print
/// Content-Type: multipart/form-data
///   file   = the 300-DPI sheet PNG, as composed (filename: <job name>.png)
///   copies = sheets to print (= prints)
///   name   = the guest's name (left out when there is none)
/// → 2xx = accepted (body: optional message); anything else = error
/// ```
class NetworkPrinterService implements PrinterService {
  NetworkPrinterService({
    required this.server,
    this.connectTimeout = const Duration(seconds: 5),
    this.timeout = const Duration(seconds: 30),
  });

  /// e.g. `http://192.168.1.50:8765` or `http://localhost:8765`.
  final Uri server;
  final Duration connectTimeout;

  /// Whole request, including upload (sheets are ~1–4 MB).
  final Duration timeout;

  /// For the admin Test button: whether anything answers HTTP at [server]
  /// (the print server has no health call). Null = reachable, else what
  /// went wrong. Never throws.
  static Future<String?> checkReachable(
    Uri server, {
    Duration timeout = const Duration(seconds: 5),
  }) async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      await () async {
        final request = await client.getUrl(server);
        final response = await request.close();
        await response.drain<void>();
      }().timeout(timeout);
      return null;
    } on TimeoutException {
      return 'No answer from $server';
    } on SocketException catch (e) {
      return 'Not reachable at $server (${e.message})';
    } on HttpException catch (e) {
      return 'Error from $server: ${e.message}';
    } finally {
      client.close(force: true);
    }
  }

  Uri get printUri => server.replace(
    path: '${server.path.replaceAll(RegExp(r'/+$'), '')}/print',
  );

  static PrinterException _failed(String message) {
    debugPrint('PrintServer: failed: $message');
    return PrinterException(message);
  }

  /// A `multipart/form-data` body with the `file`, `copies` and (when given)
  /// `name` fields.
  static ({String boundary, String fileName, Uint8List body}) formBody(
    Uint8List sheetPng, {
    required int copies,
    required String jobName,
    String? name,
  }) {
    final guest = name?.replaceAll(RegExp(r'[\r\n]'), ' ').trim() ?? '';
    const boundary = 'photobooth-form-7f3a9c2e5d1b';
    final file = jobName.toLowerCase().endsWith('.png')
        ? jobName
        : '$jobName.png';
    final safeFile = file.replaceAll(RegExp(r'["\\\r\n]'), '_');
    final body = BytesBuilder(copy: false)
      ..add(
        utf8.encode(
          '--$boundary\r\n'
          'Content-Disposition: form-data; name="copies"\r\n\r\n'
          '$copies\r\n'
          '${guest.isEmpty ? '' : '--$boundary\r\n'
                    'Content-Disposition: form-data; name="name"\r\n\r\n'
                    '$guest\r\n'}'
          '--$boundary\r\n'
          'Content-Disposition: form-data; name="file"; '
          'filename="$safeFile"\r\n'
          'Content-Type: image/png\r\n\r\n',
        ),
      )
      ..add(sheetPng)
      ..add(utf8.encode('\r\n--$boundary--\r\n'));
    return (boundary: boundary, fileName: safeFile, body: body.takeBytes());
  }

  @override
  Future<PrintResult> printSheet(
    Uint8List sheetPng, {
    required int prints,
    String jobName = 'Photobooth',
    String? name,
  }) async {
    final size = PrinterService.pngSize(sheetPng); // rejects non-PNG early
    final copies = prints;
    final form = formBody(
      sheetPng,
      copies: copies,
      jobName: jobName,
      name: name,
    );
    final started = DateTime.now();
    debugPrint(
      'PrintServer: POST $printUri file=${form.fileName} '
      '(${size.width}×${size.height}, ${(sheetPng.length / 1024).round()} KB) '
      'copies=$copies${name == null ? '' : ' name="$name"'}',
    );

    final client = HttpClient()..connectionTimeout = connectTimeout;
    try {
      final reply = await () async {
        final request = await client.postUrl(printUri);
        request.headers.contentType = ContentType(
          'multipart',
          'form-data',
          parameters: {'boundary': form.boundary},
        );
        request.contentLength = form.body.length;
        request.add(form.body);
        final response = await request.close();
        final body = await utf8.decodeStream(response);
        debugPrint(
          'PrintServer: ${response.statusCode} after '
          '${DateTime.now().difference(started).inMilliseconds} ms'
          '${body.trim().isEmpty ? '' : ': ${body.trim()}'}',
        );
        if (response.statusCode < 200 || response.statusCode >= 300) {
          throw PrinterException(
            'Print server said ${response.statusCode}'
            '${body.isEmpty ? '' : ': ${body.trim()}'}',
          );
        }
        return body.trim();
      }().timeout(timeout);
      return PrintResult(
        copies: copies,
        serverReply: reply.isEmpty ? null : reply,
      );
    } on PrinterException catch (error) {
      debugPrint('PrintServer: failed: ${error.message}');
      rethrow;
    } on TimeoutException {
      throw _failed('Print server at $server did not answer in time');
    } on SocketException catch (error) {
      throw _failed('Print server not reachable at $server (${error.message})');
    } on HttpException catch (error) {
      throw _failed('Print server error: ${error.message}');
    } finally {
      client.close(force: true);
    }
  }
}
