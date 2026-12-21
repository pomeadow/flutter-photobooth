import 'dart:isolate';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// Finds the photo windows in a frame image (step 25's `tool/find_slots`,
/// moved here in step 26 so the admin screen can do it on the device).
///
/// The windows are the large near-white rectangles, or, in a frame that has
/// see-through pixels, the large **transparent** ones (the sheet has a white
/// background under the frame, and the photos cover the windows anyway).
/// A frame with transparency is judged by transparency alone: its white
/// background would otherwise merge with the windows. Black or other
/// coloured windows aren't found. Columns of windows are
/// found first (left to right), then the windows in each column (top to
/// bottom), so the slot order is: left column top→bottom, then the next
/// column. The suggested photo count is the number of windows in the first
/// column (e.g. 4 for two 4-photo strips).
///
/// Pure Dart (`image` package); no Flutter, so `tool/find_slots` imports
/// this file directly.

/// A channel value at or above this counts as white (JPG noise allowed).
const _white = 240;

/// A pixel less opaque than this (0–1) is see-through. This is used to detect edges of transparent windows, where it could be not fully transparent.
const _seeThrough = 0.5;

/// A frame with at least this share of see-through pixels has transparent
/// windows: only see-through pixels count as window then.
const _transparentFrame = 0.01;

/// A window edge must be at least this share of the frame's size.
const _minShare = 0.05;

/// What [detectSlots] found.
typedef DetectedSlots = ({
  int width,
  int height,
  int photos,
  List<List<int>> slots,
});

/// Decodes [bytes] and finds its windows, in a background isolate (a
/// 1200×1800 frame takes a few hundred ms). Null if [bytes] is not an image
/// or no window was found.
Future<DetectedSlots?> detectSlots(Uint8List bytes) =>
    Isolate.run(() => detectSlotsSync(bytes));

DetectedSlots? detectSlotsSync(Uint8List bytes) {
  final image = img.decodeImage(bytes);
  if (image == null) return null;
  final columns = findSlots(image);
  if (columns.isEmpty) return null;
  return (
    width: image.width,
    height: image.height,
    photos: columns.first.length,
    slots: [for (final c in columns) ...c],
  );
}

/// The frame JSON for [found] (`{"photos": n, "slots": [[x, y, w, h], …]}`),
/// one slot per line.
String slotsJson(int photos, List<List<int>> slots) {
  final lines = slots.map((s) => '    [${s.join(', ')}]').join(',\n');
  return '{\n  "photos": $photos,\n  "slots": [\n$lines\n  ]\n}\n';
}

/// Windows as `[x, y, width, height]`, grouped by column (left to right),
/// each column top to bottom.
List<List<List<int>>> findSlots(img.Image image) {
  final w = image.width;
  final h = image.height;
  // Transparent windows, or (in an opaque frame) white ones.
  var seeThrough = 0;
  final clear = List.generate(h, (y) {
    final row = List<bool>.filled(w, false);
    for (var x = 0; x < w; x++) {
      if (image.getPixel(x, y).aNormalized < _seeThrough) {
        row[x] = true;
        seeThrough++;
      }
    }
    return row;
  });
  final white = seeThrough >= w * h * _transparentFrame
      ? clear
      : List.generate(h, (y) {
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
