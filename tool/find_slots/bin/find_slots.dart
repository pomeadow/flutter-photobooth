// Finds the photo windows in a frame image and prints its JSON file.
//
//   cd tool/find_slots && dart run find_slots <path to frame> [--photos 4]
//
// The windows are the large near-white rectangles. Columns of windows are
// found first (left to right), then the windows in each column (top to
// bottom), so the slot order is: left column top→bottom, then the next
// column. `photos` defaults to the number of windows in the first column
// (e.g. 4 for two 4-photo strips).
//
// Save the output next to the image with the same name and a `.json`
// extension, then check it by eye: run the app and look at the preview.
import 'dart:convert';
import 'dart:io';

import 'package:image/image.dart' as img;

// The finder itself lives in the app, which uses it in the admin screen.
// ignore: avoid_relative_lib_imports
import '../../../lib/config/slot_finder.dart';

void main(List<String> args) {
  final files = args.where((a) => !a.startsWith('--')).toList();
  final photosAt = args.indexOf('--photos');
  final photosArg = photosAt >= 0 && photosAt + 1 < args.length
      ? int.tryParse(args[photosAt + 1])
      : null;
  if (photosAt >= 0) files.remove(args[photosAt + 1]);
  if (files.length != 1 || (photosAt >= 0 && photosArg == null)) {
    stderr.writeln(
      'Usage: dart run find_slots <frame> [--photos N] (in tool/find_slots)',
    );
    exit(64);
  }

  final image = img.decodeImage(File(files.single).readAsBytesSync());
  if (image == null) {
    stderr.writeln('Could not read ${files.single} as an image.');
    exit(65);
  }
  final columns = findSlots(image);
  final slots = [for (final c in columns) ...c];
  if (slots.isEmpty) {
    stderr.writeln('No photo windows found (large near-white rectangles).');
    exit(1);
  }

  final photos = photosArg ?? columns.first.length;
  stderr.writeln(
    '${image.width}×${image.height}: ${columns.length} column(s), '
    '${slots.length} slot(s), photos: $photos',
  );
  if (!const [
    (1200, 1800),
    (1800, 1200),
  ].contains((image.width, image.height))) {
    stderr.writeln(
      'Warning: the app needs frames at 1200×1800 or 1800×1200 (4×6 in, '
      '300 DPI). Re-export the frame, then run this again.',
    );
  }

  final json = slotsJson(photos, slots);
  jsonDecode(json); // make sure it's valid JSON
  stdout.write(json);
}
