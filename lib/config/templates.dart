import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';

/// A photo slot in a frame, in frame pixels (300 DPI).
class PhotoSlot {
  const PhotoSlot(this.x, this.y, this.width, this.height);

  final int x;
  final int y;
  final int width;
  final int height;

  int get right => x + width;
  int get bottom => y + height;

  @override
  bool operator ==(Object other) =>
      other is PhotoSlot &&
      other.x == x &&
      other.y == y &&
      other.width == width &&
      other.height == height;

  @override
  int get hashCode => Object.hash(x, y, width, height);

  @override
  String toString() => 'PhotoSlot($x, $y, $width×$height)';
}

/// Where the photos go in a frame, and how many the guest picks.
///
/// The two py-photobooth layouts are [grid2x2] and [strip2x4] (slot tables
/// copied exactly from `config/load_metadata.py` — do not "tidy" them). Any
/// other frame describes itself in a JSON file next to its image (see
/// [TemplateCatalog.load]).
///
/// Every frame is a 4×6 in sheet at 300 DPI that is cut into 2 strips, so
/// printing (copies = prints, one whole sheet each) is the same for all.
class FrameLayout {
  const FrameLayout({
    required this.photosToSelect,
    required this.size,
    required this.slots,
    this.previewFull = false,
  });

  /// Horizontal frame, 1800×1200, 2×2 grid. Used when **2** photos are
  /// selected: slots get p1, p2, p1, p2 (left column = right column).
  static const grid2x2 = FrameLayout(
    photosToSelect: 2,
    size: Size(1800, 1200),
    slots: [
      PhotoSlot(40, 40, 840, 540), // top-left
      PhotoSlot(40, 620, 840, 540), // bottom-left
      PhotoSlot(920, 40, 840, 540), // top-right
      PhotoSlot(920, 620, 840, 540), // bottom-right
    ],
  );

  /// Vertical frame, 1200×1800, two identical 4-photo strips (the print is
  /// cut in half). Used when **4** photos are selected.
  static const strip2x4 = FrameLayout(
    photosToSelect: 4,
    size: Size(1200, 1800),
    slots: [
      PhotoSlot(50, 85, 500, 333),
      PhotoSlot(50, 475, 500, 333),
      PhotoSlot(50, 865, 500, 333),
      PhotoSlot(50, 1255, 500, 333),
      PhotoSlot(650, 85, 500, 333),
      PhotoSlot(650, 475, 500, 333),
      PhotoSlot(650, 865, 500, 333),
      PhotoSlot(650, 1255, 500, 333),
    ],
  );

  /// The py-photobooth layouts, used for frames without a JSON file.
  static const legacy = [grid2x2, strip2x4];

  /// Frame sizes a template may have: 4×6 in at 300 DPI, either way round.
  static const sheetSizes = [Size(1200, 1800), Size(1800, 1200)];

  /// How many photos the guest selects to use this layout. Slot `i` gets
  /// `photos[i % photosToSelect]`.
  final int photosToSelect;

  /// Frame image size in pixels.
  final Size size;
  final List<PhotoSlot> slots;

  /// Show the whole sheet as the preview, instead of only its left half.
  /// On for JSON frames (their two strips can differ); off for [legacy]
  /// frames, whose two strips are the same.
  final bool previewFull;

  bool get isLegacy => this == grid2x2 || this == strip2x4;

  /// "horizontal" or "vertical" — matches the legacy frame and swatch
  /// filenames.
  String get orientation =>
      size.width > size.height ? 'horizontal' : 'vertical';

  /// Python rule: a filename containing "horizontal" is the 2×2 grid,
  /// anything else is the vertical strip.
  static FrameLayout fromFileName(String path) =>
      path.toLowerCase().contains('horizontal') ? grid2x2 : strip2x4;

  /// Reads a frame's JSON file:
  /// `{"photos": 4, "slots": [[x, y, w, h], …], "preview": "full"|"half"}`.
  /// `preview` is optional (default "full").
  ///
  /// Checks everything except the image size against [size] (the caller
  /// passes the real image size). Throws [FormatException] naming [source].
  static FrameLayout fromJson(
    String json, {
    required Size size,
    required String source,
  }) {
    Never bad(String why) => throw FormatException('$source: $why');

    final Object? data;
    try {
      data = jsonDecode(json);
    } on FormatException catch (e) {
      bad('not valid JSON (${e.message})');
    }
    if (data is! Map<String, Object?>) bad('must be a JSON object');

    final photos = data['photos'];
    if (photos is! int) bad('"photos" must be a whole number');

    final rawSlots = data['slots'];
    if (rawSlots is! List || rawSlots.isEmpty) {
      bad('"slots" must be a non-empty list of [x, y, width, height]');
    }
    final slots = <PhotoSlot>[];
    for (final (i, raw) in rawSlots.indexed) {
      if (raw is! List || raw.length != 4 || raw.any((v) => v is! int)) {
        bad('slot $i must be [x, y, width, height] in whole pixels');
      }
      final [x, y, w, h] = raw.cast<int>();
      final slot = PhotoSlot(x, y, w, h);
      if (x < 0 ||
          y < 0 ||
          w <= 0 ||
          h <= 0 ||
          slot.right > size.width ||
          slot.bottom > size.height) {
        bad(
          'slot $i $slot is outside the '
          '${size.width.toInt()}×${size.height.toInt()} frame',
        );
      }
      slots.add(slot);
    }
    if (photos < 1 || photos > slots.length) {
      bad('"photos" must be between 1 and ${slots.length} (the slot count)');
    }

    final preview = data['preview'] ?? 'full';
    if (preview != 'full' && preview != 'half') {
      bad('"preview" must be "full" or "half"');
    }

    return FrameLayout(
      photosToSelect: photos,
      size: size,
      slots: List.unmodifiable(slots),
      previewFull: preview == 'full',
    );
  }

  @override
  String toString() =>
      'FrameLayout($photosToSelect photos, ${slots.length} slots, '
      '${size.width.toInt()}×${size.height.toInt()})';
}

/// One frame image plus everything the app needs to know about it.
class FrameTemplate {
  const FrameTemplate({
    required this.asset,
    required this.layout,
    required this.designNumber,
    required this.colour,
  });

  /// e.g. `assets/templates/photo_frame_vertical_02.png`.
  final String asset;
  final FrameLayout layout;

  /// The trailing number in the file name (0 if there is none). Legacy
  /// horizontal and vertical frames with the same number share a design.
  final int designNumber;

  /// Pixel (10,10) — the frame's main colour. Swatch fallback.
  final Color colour;

  List<PhotoSlot> get slots => layout.slots;

  /// Swatch image for the frame picker: legacy frames only,
  /// `assets/swatches/swatch_{horizontal|vertical}_0N.png` (120×120).
  /// Null for JSON frames, which show their plain [colour] circle.
  String? get swatchAsset => layout.isLegacy
      ? 'assets/swatches/swatch_${layout.orientation}_'
            '${designNumber.toString().padLeft(2, '0')}.png'
      : null;

  /// File name without folder or extension, e.g. `photo_frame_vertical_02`.
  String get name {
    final file = asset.split('/').last;
    final dot = file.lastIndexOf('.');
    return dot > 0 ? file.substring(0, dot) : file;
  }

  @override
  String toString() => 'FrameTemplate($asset, $layout, $colour)';
}

/// All frames found in [directory], sorted by path (as Python did).
///
/// Load once at startup with [TemplateCatalog.load].
class TemplateCatalog {
  TemplateCatalog(List<FrameTemplate> templates)
    : templates = List.unmodifiable(templates);

  static const String directory = 'assets/templates/';

  /// Image types a frame may be. Photos are drawn over the slots, so frames
  /// don't need transparency and may be JPG.
  static const imageExtensions = ['.png', '.jpg', '.jpeg'];

  /// Pixel sampled for each frame's colour (py-photobooth used (10,10)).
  static const Offset colourPixel = Offset(10, 10);

  final List<FrameTemplate> templates;

  /// Frames usable for [count] selected photos, in path order. The first is
  /// the default. Empty if no frame takes [count] photos.
  List<FrameTemplate> forSelectionCount(int count) => [
    for (final t in templates)
      if (t.layout.photosToSelect == count) t,
  ];

  /// The photo counts some frame takes, smallest first (e.g. `[2, 4]`).
  List<int> get selectionCounts =>
      {for (final t in templates) t.layout.photosToSelect}.toList()..sort();

  /// Finds every frame image under [directory] in the asset bundle and
  /// works out its layout:
  /// - with a JSON file of the same name (`frame.png` + `frame.json`), from
  ///   that file ([FrameLayout.fromJson]); the image must be 1200×1800 or
  ///   1800×1200;
  /// - without one, by the py-photobooth filename rule
  ///   ([FrameLayout.fromFileName]); the image must match that layout.
  ///
  /// Throws [StateError] with a clear message naming the file if a frame is
  /// the wrong size or its JSON is wrong, since photos would otherwise land
  /// in the wrong place.
  static Future<TemplateCatalog> load([AssetBundle? bundle]) async {
    bundle ??= rootBundle;
    final manifest = await AssetManifest.loadFromAssetBundle(bundle);
    final assets = manifest.listAssets().toSet();
    final paths =
        assets
            .where(
              (p) =>
                  p.startsWith(directory) &&
                  imageExtensions.any(p.toLowerCase().endsWith),
            )
            .toList()
          ..sort();

    final templates = <FrameTemplate>[];
    for (final path in paths) {
      final data = await bundle.load(path);
      final image = await _decode(data);
      try {
        final actual = Size(image.width.toDouble(), image.height.toDouble());
        final sizeText = '${image.width}×${image.height}';
        final jsonPath = '${path.substring(0, path.lastIndexOf('.'))}.json';

        final FrameLayout layout;
        if (assets.contains(jsonPath)) {
          if (!FrameLayout.sheetSizes.contains(actual)) {
            throw StateError(
              '$path is $sizeText, but frames must be 4×6 in at 300 DPI: '
              '1200×1800 or 1800×1200.',
            );
          }
          try {
            layout = FrameLayout.fromJson(
              await bundle.loadString(jsonPath),
              size: actual,
              source: jsonPath,
            );
          } on FormatException catch (e) {
            throw StateError(e.message);
          }
        } else {
          layout = FrameLayout.fromFileName(path);
          if (actual != layout.size) {
            throw StateError(
              '$path is $sizeText, but the '
              '${layout.orientation} layout needs '
              '${layout.size.width.toInt()}×${layout.size.height.toInt()}. '
              'Add $jsonPath to describe a different layout.',
            );
          }
        }

        templates.add(
          FrameTemplate(
            asset: path,
            layout: layout,
            designNumber: _designNumber(path),
            colour: await _pixel(image, colourPixel),
          ),
        );
      } finally {
        image.dispose();
      }
    }
    return TemplateCatalog(templates);
  }

  /// Trailing digits of the file name, or 0 if there are none.
  static int _designNumber(String path) {
    final match = RegExp(r'(\d+)\.[a-zA-Z]+$').firstMatch(path);
    return match == null ? 0 : int.parse(match.group(1)!);
  }

  static Future<ui.Image> _decode(ByteData data) async {
    final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
    try {
      return (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
    }
  }

  static Future<Color> _pixel(ui.Image image, Offset at) async {
    final rgba = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    final i = (at.dy.toInt() * image.width + at.dx.toInt()) * 4;
    return Color.fromARGB(
      255,
      rgba.getUint8(i),
      rgba.getUint8(i + 1),
      rgba.getUint8(i + 2),
    );
  }
}
