// Composes real photos into every frame with the app's own code
// (TemplateCatalog + CompositeService), without running the app: a quick way
// to check frame JSONs. Writes, per frame, `Name.png` (the screen sheet, what
// is saved and shared) and `Name.print.png` (what goes to the printer, when the
// frame has a print version).
//
//   tool/flutter.sh test tool/compose_frames_test.dart \
//     [--dart-define=FRAMES=<frames folder>]   default: assets/templates
//     [--dart-define=PHOTOS=<photo folder>]    default: the newest session
//     [--dart-define=OUT=<output folder>]      default: build/compose_frames
//     [--dart-define=LOOK=<look id>]           default: original (e.g. portra_400)
//
// Not in test/, so the normal test run skips it.
// ignore_for_file: avoid_print
import 'dart:io';

import 'package:flutter_photobooth/config/photo_filters.dart';
import 'package:flutter_photobooth/config/templates.dart';
import 'package:flutter_photobooth/services/composite_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

const _frames = String.fromEnvironment(
  'FRAMES',
  defaultValue: 'assets/templates',
);
const _photos = String.fromEnvironment('PHOTOS');
const _out = String.fromEnvironment(
  'OUT',
  defaultValue: 'build/compose_frames',
);
const _look = String.fromEnvironment('LOOK');

/// The newest `session_*` folder of the macOS app.
String _newestSession() {
  final home = Platform.environment['HOME']!;
  final root = Directory(
    '$home/Library/Containers/com.example.flutterPhotobooth/Data/Documents/photobooth_sessions',
  );
  final sessions =
      root.listSync().whereType<Directory>().map((d) => d.path).toList()
        ..sort();
  if (sessions.isEmpty) throw StateError('No session in ${root.path}');
  return sessions.last;
}

/// Guest photos in [folder], as the app lists them (by name = time taken).
List<String> _photosIn(String folder) {
  const skip = ['preview_strip', 'composite', 'mock_print'];
  return Directory(folder)
      .listSync()
      .whereType<File>()
      .map((f) => f.path)
      .where((path) {
        final name = p.basename(path).toLowerCase();
        return ['.jpg', '.jpeg', '.png'].any(name.endsWith) &&
            !skip.any(name.contains);
      })
      .toList()
    ..sort();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('compose every frame', () async {
    final photoFolder = _photos.isEmpty ? _newestSession() : _photos;
    final photos = _photosIn(photoFolder);
    if (photos.isEmpty) throw StateError('No photos in $photoFolder');
    final out = Directory(_out)..createSync(recursive: true);
    final look = PhotoFilter.byId(_look.isEmpty ? null : _look);

    final catalog = await TemplateCatalog.loadFrom(
      DirectoryFrameFiles(Directory(_frames)),
      requireJson: true,
      onSkip: (path, problem) => print('skip  ${p.basename(path)}: $problem'),
    );
    final composer = CompositeService();
    print('Photos: $photoFolder (${photos.length}) · look ${look.label}');

    for (final frame in catalog.templates) {
      final picked = photos.take(frame.layout.photosToSelect).toList();
      final filters = {for (final path in picked) path: look};
      for (final (template, suffix) in [
        (frame, ''),
        if (frame.printVersion case final pv?) (pv, '.print'),
      ]) {
        final sheet = await composer.compose(
          template,
          picked,
          filters: filters,
        );
        final png = await composer.encodePng(sheet);
        sheet.dispose();
        final file = File(p.join(out.path, '${frame.name}$suffix.png'));
        await file.writeAsBytes(png);
        print('ok    ${p.basename(file.path)}');
      }
    }
    composer.clearCache();
    print('Written to ${out.absolute.path}');
  }, timeout: const Timeout(Duration(minutes: 3)));
}
