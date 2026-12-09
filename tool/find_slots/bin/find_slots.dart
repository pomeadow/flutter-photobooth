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

/// A channel value at or above this counts as white (JPG noise allowed).
const _white = 240;

/// A window edge must be at least this share of the frame's size.
const _minShare = 0.05;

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

  final slotLines = slots.map((s) => '    [${s.join(', ')}]').join(',\n');
  stdout.writeln('{\n  "photos": $photos,\n  "slots": [\n$slotLines\n  ]\n}');
  // Make sure it's valid JSON.
  jsonDecode('{"slots": [${slots.map((s) => '[${s.join(',')}]').join(',')}]}');
}

/// Windows as `[x, y, width, height]`, grouped by column (left to right),
/// each column top to bottom.
List<List<List<int>>> findSlots(img.Image image) {
  final w = image.width;
  final h = image.height;
  final white = List.generate(h, (y) {
    final row = List<bool>.filled(w, false);
    for (var x = 0; x < w; x++) {
      final p = image.getPixel(x, y);
      row[x] = p.r >= _white && p.g >= _white && p.b >= _white;
    }
    return row;
  });

  // 1. Column bands: columns that are mostly white.
  final colShare = [
    for (var x = 0; x < w; x++)
      List.generate(h, (y) => white[y][x]).where((v) => v).length / h,
  ];
  final bands = _runs([
    for (final s in colShare) s > 0.3,
  ], (w * _minShare).round());

  final columns = <List<List<int>>>[];
  for (final (x0, x1) in bands) {
    // 2. Rows that are white across the middle of the band.
    final inset = ((x1 - x0) * 0.1).round();
    bool rowWhite(int y) {
      var count = 0;
      for (var x = x0 + inset; x < x1 - inset; x++) {
        if (white[y][x]) count++;
      }
      return count >= (x1 - x0 - 2 * inset) * 0.98;
    }

    final rows = _runs([
      for (var y = 0; y < h; y++) rowWhite(y),
    ], (h * _minShare).round());
    final column = <List<int>>[];
    for (final (y0, y1) in rows) {
      // 3. Exact left/right edges within this window's rows.
      bool colWhite(int x) {
        var count = 0;
        for (var y = y0; y < y1; y++) {
          if (white[y][x]) count++;
        }
        return count >= (y1 - y0) * 0.98;
      }

      final xs = _runs([
        for (var x = 0; x < w; x++) colWhite(x),
      ], (w * _minShare).round()).where((r) => r.$1 < x1 && r.$2 > x0);
      if (xs.isEmpty) continue;
      final (left, right) = xs.first;
      column.add([left, y0, right - left, y1 - y0]);
    }
    if (column.isNotEmpty) columns.add(column);
  }
  return columns;
}

/// Runs of `true` at least [minLength] long, as `(start, end)` (end
/// exclusive).
List<(int, int)> _runs(List<bool> values, int minLength) {
  final runs = <(int, int)>[];
  int? start;
  for (var i = 0; i <= values.length; i++) {
    final on = i < values.length && values[i];
    if (on && start == null) start = i;
    if (!on && start != null) {
      if (i - start >= minLength) runs.add((start, i));
      start = null;
    }
  }
  return runs;
}
