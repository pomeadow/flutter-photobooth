import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_photobooth/app.dart';
import 'package:flutter_photobooth/config/templates.dart';
import 'package:flutter_photobooth/services/composite_service.dart';
import 'package:flutter_photobooth/services/printer_service.dart';
import 'package:flutter_photobooth/services/session_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../support/fake_bundle.dart';
import '../support/fake_camera.dart';

/// Real services end to end (no UI): fake photos → session → composite →
/// saveAndPrint → file on disk + mock print job.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    '2 photos, 3 prints: 1800×1200 @300 DPI saved, 3 copies printed',
    () async {
      final root = await Directory.systemTemp.createTemp('pipeline_');
      addTearDown(() => root.delete(recursive: true));
      final session = SessionService(root: root);
      final bundle = legacyFrameBundle();
      final composer = CompositeService(bundle: bundle);
      final printer = MockPrinterService();
      final catalog = await TemplateCatalog.load(bundle);

      await session.createSession();
      final camera = FakeCameraService(warmUp: Duration.zero);
      await camera.start();
      for (var i = 0; i < 2; i++) {
        final shot = await camera.capture();
        await session.savePhoto(shot.bytes, extension: shot.extension);
      }
      camera.dispose();

      final photos = [for (final f in await session.listPhotos()) f.path];
      final sheet = await composer.compose(
        catalog.forSelectionCount(2).first,
        photos,
      );
      final file = await saveAndPrint(
        sheet: sheet,
        prints: 3,
        composer: composer,
        session: session,
        printer: printer,
        name: 'Ann Tan',
      );
      sheet.dispose();

      expect(p.basename(file.path), startsWith('final_composite_'));
      final png = await file.readAsBytes();
      final size = PrinterService.pngSize(png);
      expect([size.width, size.height], [1800, 1200]);
      // pHYs = 11811 px/m (300 DPI).
      expect(ByteData.sublistView(png).getUint32(41), 11811);
      expect(printer.jobs.single.copies, 3);
      expect(printer.names, ['Ann Tan']);
      // No print version: the printer gets exactly the saved file.
      expect(printer.pngs.single, png);

      // Decodes fine (it's what gets printed).
      final codec = await ui.instantiateImageCodec(png);
      expect((await codec.getNextFrame()).image.width, 1800);
      composer.clearCache();
    },
  );

  test(
    'print version: printed, while the saved file is the screen sheet',
    () async {
      final root = await Directory.systemTemp.createTemp('pipeline_');
      addTearDown(() => root.delete(recursive: true));
      final session = SessionService(root: root);
      final composer = CompositeService(bundle: legacyFrameBundle());
      final printer = MockPrinterService();
      await session.createSession();

      ui.Image solid(ui.Color colour) {
        final recorder = ui.PictureRecorder();
        ui.Canvas(recorder).drawRect(
          const ui.Rect.fromLTWH(0, 0, 1200, 1800),
          ui.Paint()..color = colour,
        );
        final picture = recorder.endRecording();
        final image = picture.toImageSync(1200, 1800);
        picture.dispose();
        return image;
      }

      final screen = solid(const ui.Color(0xFFFF0000));
      final print = solid(const ui.Color(0xFF0000FF));
      final file = await saveAndPrint(
        sheet: screen,
        printSheet: print,
        prints: 1,
        composer: composer,
        session: session,
        printer: printer,
      );
      screen.dispose();
      print.dispose();

      Future<List<int>> firstPixel(Uint8List png) async {
        final image = (await (await ui.instantiateImageCodec(
          png,
        )).getNextFrame()).image;
        final data = (await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
        image.dispose();
        return [data.getUint8(0), data.getUint8(1), data.getUint8(2)];
      }

      expect(await firstPixel(await file.readAsBytes()), [255, 0, 0]);
      final printed = printer.pngs.single;
      expect(await firstPixel(printed), [0, 0, 255]);
      expect(ByteData.sublistView(printed).getUint32(41), 11811); // 300 DPI
    },
  );

  test(
    'a failed print, or print version, still hands over the sheet',
    () async {
      final root = await Directory.systemTemp.createTemp('pipeline_');
      addTearDown(() => root.delete(recursive: true));
      final session = SessionService(root: root);
      await session.createSession();
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder).drawPaint(ui.Paint());
      final sheet = recorder.endRecording().toImageSync(1200, 1800);
      addTearDown(sheet.dispose);

      for (final (printer, badVersion) in <(PrinterService, bool)>[
        (_BrokenPrinter(), false),
        (MockPrinterService(), true),
      ]) {
        final printVersion = badVersion
            ? (Future<ui.Image>.error(StateError('no frame'))..ignore())
            : null;
        final saved = <(File, Uint8List)>[];
        await expectLater(
          saveAndPrint(
            sheet: sheet,
            printSheet: printVersion,
            prints: 1,
            composer: CompositeService(bundle: legacyFrameBundle()),
            session: session,
            printer: printer,
            onSaved: (file, png) => saved.add((file, png)),
          ),
          throwsA(anything),
        );
        final (file, png) = saved.single;
        expect(await file.readAsBytes(), png);
      }
    },
  );
}

class _BrokenPrinter extends PrinterService {
  @override
  Future<PrintResult> printSheet(
    Uint8List png, {
    required int prints,
    String jobName = '',
    String? name,
  }) async => throw PrinterException('Print server not reachable');
}
