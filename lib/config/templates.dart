import 'dart:convert';
import 'dart:io';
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
    this.files,
    this.printVersion,
  });

  /// e.g. `assets/templates/photo_frame_vertical_02.png`, or a full file path
  /// for a theme pack's frame (step 26).
  final String asset;

  /// Where [asset] is read from. Null = the app bundle.
  final FrameFiles? files;
  final FrameLayout layout;

  /// The trailing number in the file name (0 if there is none). Legacy
  /// horizontal and vertical frames with the same number share a design.
  final int designNumber;

  /// Pixel (10,10) — the frame's main colour. Swatch fallback.
  final Color colour;

  /// The design made for printing (`<name>.print.png` next to the frame,
  /// with its own JSON), with the margins the printer needs drawn in. Null =
  /// this frame is printed as it is shown.
  final FrameTemplate? printVersion;

  /// The frame to build the printed sheet from.
  FrameTemplate get forPrint => printVersion ?? this;

  List<PhotoSlot> get slots => layout.slots;

  /// This frame with [print] as its [printVersion].
  FrameTemplate withPrintVersion(FrameTemplate print) => FrameTemplate(
    asset: asset,
    layout: layout,
    designNumber: designNumber,
    colour: colour,
    files: files,
    printVersion: print,
  );

  /// Swatch image for the frame picker: legacy frames only,
  /// `assets/swatches/swatch_{horizontal|vertical}_0N.png` (120×120).
  /// Null for JSON frames, which show their plain [colour] circle.
  String? get swatchAsset => layout.isLegacy
      ? 'assets/swatches/swatch_${layout.orientation}_'
            '${designNumber.toString().padLeft(2, '0')}.png'
      : null;

  /// File name without folder or extension, e.g. `photo_frame_vertical_02`.
  String get name {
    final file = asset.split(RegExp(r'[/\\]')).last;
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

  /// A frame's print version is named like the frame plus this before the
  /// extension: `Snow.png` → `Snow.print.png` (any image type).
  static const printSuffix = '.print';

  /// Whether [path] is a frame's print version (`Snow.print.png`).
  static bool isPrintVersion(String path) =>
      _stem(path).toLowerCase().endsWith(printSuffix);

  /// The screen frame's base name for a print version (`Snow.print.png` →
  /// `Snow`), or the base name of any other image.
  static String screenName(String path) {
    final stem = _stem(path);
    return isPrintVersion(path)
        ? stem.substring(0, stem.length - printSuffix.length)
        : stem;
  }

  /// File name without folder or extension.
  static String _stem(String path) {
    final file = path.split(RegExp(r'[/\\]')).last;
    final dot = file.lastIndexOf('.');
    return dot > 0 ? file.substring(0, dot) : file;
  }

  /// Folder part of [path], to pair files in the same folder only.
  static String _folder(String path) {
    final i = path.lastIndexOf(RegExp(r'[/\\]'));
    return i < 0 ? '' : path.substring(0, i);
  }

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
  static Future<TemplateCatalog> load([AssetBundle? bundle]) =>
      loadFrom(BundleFrameFiles(bundle));

  /// Like [load], from any [files] (the bundle or a theme pack's `frames/`
  /// folder).
  ///
  /// [requireJson]: frames without a JSON are not guessed from their name
  /// but reported (theme packs: the filename rule would silently treat any
  /// 1200×1800 image as the old strip layout).
  ///
  /// [onSkip]: when given, a bad frame is reported to it and left out
  /// instead of throwing, so one bad file in a pack can't stop the app.
  ///
  /// A frame's print version (`Snow.print.png` + `Snow.print.json`, see
  /// [printSuffix]) is never a frame of its own: it becomes that frame's
  /// [FrameTemplate.printVersion]. It always needs its JSON, the same sheet
  /// size, photo count and number of windows as the frame (window *i* holds
  /// the same photo in both). If it can't be used, the frame is left out too
  /// (reported for both files), so a guest never gets the cut-off print.
  static Future<TemplateCatalog> loadFrom(
    FrameFiles files, {
    bool requireJson = false,
    void Function(String path, String problem)? onSkip,
  }) async {
    final all = await files.list();
    final images =
        all.where((p) => imageExtensions.any(p.toLowerCase().endsWith)).toList()
          ..sort();
    final frames = [
      for (final p in images)
        if (!isPrintVersion(p)) p,
    ];
    String key(String path) =>
        '${_folder(path)}/${screenName(path)}'.toLowerCase();
    final framesByKey = {for (final p in frames) key(p): p};

    // Print versions, by the frame they belong to. Ones without a frame are
    // reported here; the rest are loaded with their frame below.
    final prints = <String, String>{};
    for (final path in images.where(isPrintVersion)) {
      final frame = framesByKey[key(path)];
      if (frame == null) {
        final problem =
            '${files.label(path)} is a print version, but there is no '
            'frame named ${screenName(path)} next to it.';
        if (onSkip == null) throw StateError(problem);
        onSkip(path, problem);
      } else if (prints.containsKey(frame)) {
        final problem =
            '${files.label(frame)} has two print versions: '
            '${files.label(prints[frame]!)} and ${files.label(path)}.';
        if (onSkip == null) throw StateError(problem);
        onSkip(path, problem);
      } else {
        prints[frame] = path;
      }
    }

    final templates = <FrameTemplate>[];
    for (final path in frames) {
      final printPath = prints[path];
      var failed = path;
      try {
        var template = await _template(
          files,
          path,
          all,
          requireJson: requireJson,
        );
        if (printPath != null) {
          failed = printPath;
          final print = await _template(
            files,
            printPath,
            all,
            requireJson: true,
          );
          _checkPrintVersion(files, template, print);
          template = template.withPrintVersion(print);
        }
        templates.add(template);
      } catch (e) {
        if (onSkip == null) rethrow;
        final problem = e is StateError
            ? e.message
            : '${files.label(failed)} could not be read: $e';
        onSkip(path, problem);
        if (printPath != null && failed == printPath) {
          onSkip(printPath, problem);
        }
      }
    }
    return TemplateCatalog(templates);
  }

  /// Throws [StateError] unless [print] can stand in for [frame] when
  /// printing.
  static void _checkPrintVersion(
    FrameFiles files,
    FrameTemplate frame,
    FrameTemplate print,
  ) {
    final a = files.label(frame.asset), b = files.label(print.asset);
    String size(FrameLayout l) =>
        '${l.size.width.toInt()}×${l.size.height.toInt()}';
    if (print.layout.size != frame.layout.size) {
      throw StateError(
        '$b is ${size(print.layout)}, but $a is ${size(frame.layout)}; '
        'a print version must be the same size.',
      );
    }
    if (print.layout.photosToSelect != frame.layout.photosToSelect) {
      throw StateError(
        '$b takes ${print.layout.photosToSelect} photos, but $a takes '
        '${frame.layout.photosToSelect}; they must match.',
      );
    }
    if (print.slots.length != frame.slots.length) {
      throw StateError(
        '$b has ${print.slots.length} photo windows, but $a has '
        '${frame.slots.length}; they must match (in the same order).',
      );
    }
  }

  static Future<FrameTemplate> _template(
    FrameFiles files,
    String path,
    Set<String> all, {
    required bool requireJson,
  }) async {
    final name = files.label(path);
    final image = await _decode(await files.bytes(path));
    try {
      final actual = Size(image.width.toDouble(), image.height.toDouble());
      final sizeText = '${image.width}×${image.height}';
      final wanted = '${path.substring(0, path.lastIndexOf('.'))}.json';
      // Capitals don't matter (`Snow.PNG` + `snow.json`); an exact name wins.
      final jsonPath = all.contains(wanted)
          ? wanted
          : all.firstWhere(
              (f) => f.toLowerCase() == wanted.toLowerCase(),
              orElse: () => wanted,
            );
      final jsonName = files.label(jsonPath);

      final FrameLayout layout;
      if (all.contains(jsonPath)) {
        if (!FrameLayout.sheetSizes.contains(actual)) {
          throw StateError(
            '$name is $sizeText, but frames must be 4×6 in at 300 DPI: '
            '1200×1800 or 1800×1200.',
          );
        }
        try {
          layout = FrameLayout.fromJson(
            await files.text(jsonPath),
            size: actual,
            source: jsonName,
          );
        } on FormatException catch (e) {
          throw StateError(e.message);
        }
      } else if (requireJson) {
        throw StateError(
          '$name has no $jsonName describing its photo slots, so it is not '
          'offered to guests yet.',
        );
      } else {
        layout = FrameLayout.fromFileName(path);
        if (actual != layout.size) {
          throw StateError(
            '$name is $sizeText, but the '
            '${layout.orientation} layout needs '
            '${layout.size.width.toInt()}×${layout.size.height.toInt()}. '
            'Add $jsonName to describe a different layout.',
          );
        }
      }

      return FrameTemplate(
        asset: path,
        layout: layout,
        designNumber: _designNumber(path),
        colour: await _pixel(image, colourPixel),
        files: files is BundleFrameFiles ? null : files,
      );
    } finally {
      image.dispose();
    }
  }

  /// Trailing digits of the file name, or 0 if there are none.
  static int _designNumber(String path) {
    final match = RegExp(r'(\d+)\.[a-zA-Z]+$').firstMatch(path);
    return match == null ? 0 : int.parse(match.group(1)!);
  }

  static Future<ui.Image> _decode(Uint8List bytes) async {
    final codec = await ui.instantiateImageCodec(bytes);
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

/// Where frame files come from: the app bundle ([BundleFrameFiles]) or a
/// folder on disk ([DirectoryFrameFiles], a theme pack's `frames/`).
abstract class FrameFiles {
  /// Every file (images and JSON), as paths [bytes] and [text] accept.
  Future<Set<String>> list();

  Future<Uint8List> bytes(String path);

  Future<String> text(String path);

  /// How [path] is named in messages.
  String label(String path) => path;
}

/// Files under [TemplateCatalog.directory] in the asset bundle.
class BundleFrameFiles extends FrameFiles {
  BundleFrameFiles([AssetBundle? bundle]) : bundle = bundle ?? rootBundle;

  final AssetBundle bundle;

  @override
  Future<Set<String>> list() async {
    final manifest = await AssetManifest.loadFromAssetBundle(bundle);
    return manifest
        .listAssets()
        .where((p) => p.startsWith(TemplateCatalog.directory))
        // macOS puts .DS_Store in asset folders; it's listed but can't load.
        .where((p) => !p.split('/').last.startsWith('.'))
        .toSet();
  }

  @override
  Future<Uint8List> bytes(String path) async =>
      (await bundle.load(path)).buffer.asUint8List();

  @override
  Future<String> text(String path) => bundle.loadString(path);
}

/// Files directly inside [directory] (not subfolders), as full paths.
class DirectoryFrameFiles extends FrameFiles {
  DirectoryFrameFiles(this.directory);

  final Directory directory;

  @override
  Future<Set<String>> list() async {
    if (!await directory.exists()) return {};
    return {
      await for (final entity in directory.list(followLinks: false))
        if (entity is File) entity.path,
    };
  }

  @override
  Future<Uint8List> bytes(String path) => File(path).readAsBytes();

  @override
  Future<String> text(String path) => File(path).readAsString();

  /// `frames/<file>`, shorter than the full path.
  @override
  String label(String path) => 'frames/${path.split(RegExp(r'[/\\]')).last}';
}
