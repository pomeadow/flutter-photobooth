import 'dart:convert';

import 'package:flutter/services.dart';

import 'package:flutter_photobooth/config/templates.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_bundle.dart';

const stripSlots = [
  [40, 80, 500, 330],
  [40, 450, 500, 330],
  [40, 820, 500, 330],
  [40, 1190, 500, 330],
  [640, 80, 500, 330],
  [640, 450, 500, 330],
  [640, 820, 500, 330],
  [640, 1190, 500, 330],
];

String sidecar({
  Object? photos = 4,
  Object? slots = stripSlots,
  String? preview,
}) => jsonEncode({'photos': ?photos, 'slots': ?slots, 'preview': ?preview});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('FrameLayout', () {
    test('filename rule: "horizontal" → 2×2 grid, else vertical strips', () {
      expect(
        FrameLayout.fromFileName(
          'assets/templates/Photo_Frame_HORIZONTAL_1.png',
        ),
        FrameLayout.grid2x2,
      );
      expect(
        FrameLayout.fromFileName(
          'assets/templates/photo_frame_vertical_01.png',
        ),
        FrameLayout.strip2x4,
      );
    });

    test('slot tables match py-photobooth exactly', () {
      String fmt(FrameLayout l) =>
          l.slots.map((s) => '${s.x},${s.y},${s.width},${s.height}').join(' ');
      expect(
        fmt(FrameLayout.grid2x2),
        '40,40,840,540 40,620,840,540 920,40,840,540 920,620,840,540',
      );
      expect(
        fmt(FrameLayout.strip2x4),
        '50,85,500,333 50,475,500,333 50,865,500,333 50,1255,500,333 '
        '650,85,500,333 650,475,500,333 650,865,500,333 650,1255,500,333',
      );
    });

    test('every slot fits inside its frame', () {
      for (final layout in FrameLayout.legacy) {
        for (final slot in layout.slots) {
          expect(slot.x, greaterThanOrEqualTo(0));
          expect(slot.y, greaterThanOrEqualTo(0));
          expect(slot.right, lessThanOrEqualTo(layout.size.width));
          expect(slot.bottom, lessThanOrEqualTo(layout.size.height));
        }
      }
    });
  });

  group('TemplateCatalog.load (installed frames)', () {
    // The OCC Christmas strips: 7 JPGs, each with a JSON and a print version
    // (`<name>.print.jpg` + its own JSON). Update these numbers when frames
    // are swapped.
    late TemplateCatalog catalog;
    late Set<String> assets;
    setUpAll(() async {
      catalog = await TemplateCatalog.load();
      assets = (await AssetManifest.loadFromAssetBundle(rootBundle))
          .listAssets()
          .toSet();
    });

    test('finds the 7 frames, sorted by path', () {
      final paths = catalog.templates.map((t) => t.asset).toList();
      expect(paths.length, 7);
      expect(paths, [...paths]..sort());
      expect(
        paths.first,
        contains('OCC-Christmas-Strips-01-'),
        reason: 'default',
      );
    });

    test('every frame is a JSON-described 4-photo strip sheet', () {
      for (final t in catalog.templates) {
        final base = t.asset.substring(0, t.asset.lastIndexOf('.'));
        expect(assets, contains('$base.json'), reason: t.asset);
        expect(t.layout.isLegacy, isFalse, reason: t.asset);
        expect(t.layout.photosToSelect, 4, reason: t.asset);
        expect(t.layout.size, const Size(1200, 1800), reason: t.asset);
        expect(t.slots.length, 8, reason: t.asset);
        expect(t.layout.previewFull, isTrue, reason: t.asset);
        expect(t.swatchAsset, isNull, reason: t.asset);
      }
    });

    test('every frame has a matching print version', () {
      for (final t in catalog.templates) {
        final print = t.printVersion;
        expect(print, isNotNull, reason: t.asset);
        expect(print!.name, '${t.name}.print');
        expect(print.layout.size, t.layout.size, reason: print.asset);
        expect(print.layout.photosToSelect, 4, reason: print.asset);
        expect(print.slots.length, t.slots.length, reason: print.asset);
        expect(print.slots, isNot(t.slots), reason: 'its own windows');
      }
    });

    test('only 4 photos can be selected', () {
      expect(catalog.selectionCounts, [4]);
      expect(catalog.forSelectionCount(4).length, 7);
      expect(catalog.forSelectionCount(2), isEmpty);
    });
  });

  group('TemplateCatalog.load (JSON frames)', () {
    late List<int> portrait;
    setUpAll(() {
      portrait = frameImage(1200, 1800);
    });

    Future<TemplateCatalog> load(Map<String, Object> files) =>
        TemplateCatalog.load(
          FakeBundle({
            for (final MapEntry(:key, :value) in files.entries)
              key: value is String ? utf8.encode(value) : value as List<int>,
          }),
        );

    test('reads photos, slots and a full preview from the JSON', () async {
      final catalog = await load({
        'assets/templates/occ_strips_01.png': portrait,
        'assets/templates/occ_strips_01.json': sidecar(),
      });
      final t = catalog.templates.single;
      expect(t.layout.photosToSelect, 4);
      expect(t.slots.length, 8);
      expect(t.slots.first, const PhotoSlot(40, 80, 500, 330));
      expect(t.layout.size, const Size(1200, 1800));
      expect(t.layout.previewFull, isTrue);
      expect(t.layout.isLegacy, isFalse);
      expect(t.designNumber, 1);
      expect(t.name, 'occ_strips_01');
      expect(t.swatchAsset, isNull, reason: 'JSON frames use the colour');
      expect(t.colour, const Color(0xFFC8141E));
    });

    test('"preview": "half" shows the left half', () async {
      final catalog = await load({
        'assets/templates/a.png': portrait,
        'assets/templates/a.json': sidecar(preview: 'half'),
      });
      expect(catalog.templates.single.layout.previewFull, isFalse);
    });

    test('lists JPG frames; a name without a number is design 0', () async {
      final catalog = await load({
        'assets/templates/candle.jpg': frameImage(1200, 1800, jpg: true),
        'assets/templates/candle.json': sidecar(),
      });
      expect(catalog.templates.single.asset, 'assets/templates/candle.jpg');
      expect(catalog.templates.single.designNumber, 0);
    });

    test('mixes legacy and JSON frames, grouped by photo count', () async {
      final catalog = await load({
        'assets/templates/b_new.png': portrait,
        'assets/templates/b_new.json': sidecar(),
        'assets/templates/a_new.png': portrait,
        'assets/templates/a_new.json': sidecar(),
        'assets/templates/photo_frame_horizontal_01.png': frameImage(
          1800,
          1200,
        ),
      });
      expect(catalog.selectionCounts, [2, 4]);
      expect(catalog.forSelectionCount(4).map((t) => t.name), [
        'a_new',
        'b_new',
      ], reason: 'path order; the first is the default');
      final legacy = catalog.forSelectionCount(2).single;
      expect(legacy.layout, same(FrameLayout.grid2x2));
      expect(legacy.layout.previewFull, isFalse);
      expect(legacy.swatchAsset, 'assets/swatches/swatch_horizontal_01.png');
      expect(catalog.forSelectionCount(3), isEmpty);
    });

    test('only 4-photo frames → counts [4]', () async {
      final catalog = await load({
        'assets/templates/a.png': portrait,
        'assets/templates/a.json': sidecar(),
      });
      expect(catalog.selectionCounts, [4]);
      expect(catalog.forSelectionCount(2), isEmpty);
    });

    Future<void> expectError(Map<String, Object> files, String message) =>
        expectLater(
          load(files),
          throwsA(
            isA<StateError>().having(
              (e) => e.message,
              'message',
              contains(message),
            ),
          ),
        );

    test('rejects a frame that is not 4×6 at 300 DPI', () async {
      await expectError({
        'assets/templates/a.png': frameImage(1066, 1600),
        'assets/templates/a.json': sidecar(),
      }, 'assets/templates/a.png is 1066×1600');
    });

    test('rejects a legacy frame of the wrong size', () async {
      await expectError({
        'assets/templates/photo_frame_vertical_01.png': frameImage(1066, 1600),
      }, 'needs 1200×1800');
    });

    test('rejects bad JSON, naming the file', () async {
      await expectError({
        'assets/templates/a.png': portrait,
        'assets/templates/a.json': '{"photos": 4,',
      }, 'assets/templates/a.json: not valid JSON');
      await expectError({
        'assets/templates/a.png': portrait,
        'assets/templates/a.json': '[]',
      }, 'must be a JSON object');
    });

    test('rejects a missing or wrong "photos"', () async {
      await expectError({
        'assets/templates/a.png': portrait,
        'assets/templates/a.json': sidecar(photos: null),
      }, '"photos" must be a whole number');
      await expectError({
        'assets/templates/a.png': portrait,
        'assets/templates/a.json': sidecar(photos: 9),
      }, '"photos" must be between 1 and 8');
      await expectError({
        'assets/templates/a.png': portrait,
        'assets/templates/a.json': sidecar(photos: 0),
      }, '"photos" must be between 1 and 8');
    });

    test('rejects missing or malformed slots', () async {
      await expectError({
        'assets/templates/a.png': portrait,
        'assets/templates/a.json': sidecar(slots: null),
      }, '"slots" must be a non-empty list');
      await expectError({
        'assets/templates/a.png': portrait,
        'assets/templates/a.json': sidecar(
          slots: [
            [1, 2, 3],
          ],
        ),
      }, 'slot 0 must be [x, y, width, height]');
      await expectError({
        'assets/templates/a.png': portrait,
        'assets/templates/a.json': sidecar(
          slots: [
            [0, 0, 10.5, 10],
          ],
        ),
      }, 'slot 0 must be');
    });

    test('rejects a slot outside the frame', () async {
      await expectError({
        'assets/templates/a.png': portrait,
        'assets/templates/a.json': sidecar(
          photos: 1,
          slots: [
            [800, 0, 500, 300],
          ],
        ),
      }, 'slot 0 PhotoSlot(800, 0, 500×300) is outside the 1200×1800 frame');
    });

    test('rejects an unknown "preview"', () async {
      await expectError({
        'assets/templates/a.png': portrait,
        'assets/templates/a.json': sidecar(preview: 'quarter'),
      }, '"preview" must be "full" or "half"');
    });
  });

  group('print versions (Name.print.png)', () {
    late List<int> portrait;
    late List<int> landscape;
    setUpAll(() {
      portrait = frameImage(1200, 1800);
      landscape = frameImage(1800, 1200);
    });

    const printSlots = [
      [60, 100, 480, 310],
      [60, 460, 480, 310],
      [60, 820, 480, 310],
      [60, 1180, 480, 310],
      [660, 100, 480, 310],
      [660, 460, 480, 310],
      [660, 820, 480, 310],
      [660, 1180, 480, 310],
    ];

    FakeBundle bundle(Map<String, Object> files) => FakeBundle({
      for (final MapEntry(:key, :value) in files.entries)
        'assets/templates/$key': value is String
            ? utf8.encode(value)
            : value as List<int>,
    });

    Future<TemplateCatalog> load(Map<String, Object> files) =>
        TemplateCatalog.load(bundle(files));

    Future<(TemplateCatalog, Map<String, String>)> loadSkipping(
      Map<String, Object> files,
    ) async {
      final skipped = <String, String>{};
      final catalog = await TemplateCatalog.loadFrom(
        BundleFrameFiles(bundle(files)),
        requireJson: true,
        onSkip: (path, problem) => skipped[path.split('/').last] = problem,
      );
      return (catalog, skipped);
    }

    test('linked to its frame, never offered on its own', () async {
      final catalog = await load({
        'snow.png': portrait,
        'snow.json': sidecar(),
        'snow.print.png': portrait,
        'snow.print.json': sidecar(slots: printSlots),
        'tree.png': portrait,
        'tree.json': sidecar(),
      });
      expect(catalog.templates.map((t) => t.name), ['snow', 'tree']);
      final snow = catalog.templates.first;
      expect(snow.printVersion!.asset, 'assets/templates/snow.print.png');
      expect(identical(snow.forPrint, snow.printVersion), isTrue);
      expect(snow.slots.first, const PhotoSlot(40, 80, 500, 330));
      expect(snow.forPrint.slots.first, const PhotoSlot(60, 100, 480, 310));
      final tree = catalog.templates.last;
      expect(tree.printVersion, isNull);
      expect(identical(tree.forPrint, tree), isTrue);
    });

    test('any image type, mixed', () async {
      final catalog = await load({
        'snow.png': portrait,
        'snow.json': sidecar(),
        'snow.print.jpg': frameImage(1200, 1800, jpg: true),
        'snow.print.json': sidecar(slots: printSlots),
      });
      expect(
        catalog.templates.single.printVersion!.asset,
        'assets/templates/snow.print.jpg',
      );
    });

    final broken = <String, Map<String, Object> Function()>{
      'no frame for it': () => {
        'snow.print.png': portrait,
        'snow.print.json': sidecar(),
      },
      'a different size': () => {
        'snow.png': portrait,
        'snow.json': sidecar(),
        'snow.print.png': landscape,
        'snow.print.json': sidecar(
          slots: [
            [40, 40, 840, 540],
            [40, 620, 840, 540],
            [920, 40, 840, 540],
            [920, 620, 840, 540],
            [40, 40, 100, 100],
            [40, 40, 100, 100],
            [40, 40, 100, 100],
            [40, 40, 100, 100],
          ],
        ),
      },
      'a different photo count': () => {
        'snow.png': portrait,
        'snow.json': sidecar(),
        'snow.print.png': portrait,
        'snow.print.json': sidecar(photos: 2, slots: printSlots),
      },
      'a different number of windows': () => {
        'snow.png': portrait,
        'snow.json': sidecar(),
        'snow.print.png': portrait,
        'snow.print.json': sidecar(slots: printSlots.take(4).toList()),
      },
      'no JSON for the print version': () => {
        'snow.png': portrait,
        'snow.json': sidecar(),
        'snow.print.png': portrait,
      },
    };

    for (final MapEntry(key: what, value: files) in broken.entries) {
      test('$what: throws, or skips the frame when reporting', () async {
        await expectLater(load(files()), throwsStateError);
        final (catalog, skipped) = await loadSkipping(files());
        expect(catalog.templates, isEmpty, reason: 'never print cut-off art');
        expect(skipped.keys, contains('snow.print.png'));
        expect(skipped['snow.print.png'], contains('snow.print'));
      });
    }

    test('a print version problem names both files', () async {
      final (_, skipped) = await loadSkipping({
        'snow.png': portrait,
        'snow.json': sidecar(),
        'snow.print.png': portrait,
        'snow.print.json': sidecar(photos: 2, slots: printSlots),
      });
      expect(skipped['snow.png'], contains('snow.png'));
      expect(skipped['snow.png'], contains('snow.print.png'));
    });

    test('isPrintVersion / screenName', () {
      expect(TemplateCatalog.isPrintVersion('a/Snow.print.png'), isTrue);
      expect(TemplateCatalog.isPrintVersion('a/Snow.PRINT.jpg'), isTrue);
      expect(TemplateCatalog.isPrintVersion('a/Snow.png'), isFalse);
      expect(TemplateCatalog.isPrintVersion('a/blueprint.png'), isFalse);
      expect(TemplateCatalog.screenName('a/Snow.print.png'), 'Snow');
      expect(TemplateCatalog.screenName('a/Snow.png'), 'Snow');
    });
  });
}
