import 'dart:typed_data';

import 'package:flutter_photobooth/config/photo_filters.dart';
import 'package:flutter_photobooth/config/templates.dart';
import 'package:flutter_photobooth/screens/filter_screen.dart';
import 'package:flutter_photobooth/screens/print_screen.dart';
import 'package:flutter_photobooth/screens/selection_screen.dart';
import 'package:flutter_photobooth/widgets/selectable_image.dart';
import 'package:flutter_photobooth/widgets/start_over_bar.dart';
import 'package:flutter_photobooth/widgets/themed_button.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/app_font.dart';
import 'selection_screen_test.dart' show kTransparentImage, tinyImage;

const photos = ['p1.jpg', 'p2.jpg', 'p3.jpg', 'p4.jpg'];

/// The screens with Start Over, laid out in the real font at 1920×1080.
void main() {
  setUpAll(loadAppFont);

  Future<void> pumpScreen(
    WidgetTester tester,
    Widget screen, {
    Size size = const Size(1920, 1080),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: screen));
    await tester.pump();
    expect(tester.takeException(), isNull, reason: 'nothing overflows');
  }

  ImageProvider image(String _) =>
      MemoryImage(Uint8List.fromList(kTransparentImage));

  Rect button(WidgetTester tester, String label) => tester.getRect(
    find.ancestor(of: find.text(label), matching: find.byType(ThemedButton)),
  );

  List<Rect> rects(WidgetTester tester, Finder finder) => [
    for (final e in finder.evaluate())
      tester.getRect(find.byElementPredicate((x) => x == e)),
  ];

  /// Full size (not shrunk by the cap), at the left margin.
  void expectStartOver(WidgetTester tester) {
    final b = button(tester, 'Start Over');
    final natural = tester.getSize(
      find.ancestor(
        of: find.text('Start Over'),
        matching: find.byType(ThemedButton),
      ),
    );
    expect(b.left, 60);
    expect(b.width, closeTo(natural.width, 0.5), reason: 'not shrunk');
  }

  Rect look(WidgetTester tester, PhotoFilter f) =>
      tester.getRect(find.byKey(ValueKey('look-${f.id}')).first);

  ScrollPosition looks(WidgetTester tester) => tester
      .state<ScrollableState>(
        find.descendant(
          of: find.byKey(const Key('look-panel')),
          matching: find.byType(Scrollable),
        ),
      )
      .position;

  testWidgets('Look: photos left, all 8 looks in two columns right', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      FilterScreen(
        filters: PhotoFilter.presets.take(8).toList(),
        photoPaths: photos,
        imageFor: image,
        onNext: (_) {},
        onStartOver: () {},
      ),
    );
    expectStartOver(tester);
    final next = button(tester, 'Next: Choose Template');
    expect(next.right, 1860);
    expect(
      next.center.dy,
      closeTo(button(tester, 'Start Over').center.dy, 0.5),
    );
    final lastPhoto = tester.getRect(
      find.byKey(const ValueKey('look-photo-p4.jpg')),
    );
    expect(lastPhoto.size, const Size(620, 349));
    final tiles = [
      for (final f in PhotoFilter.presets.take(8)) look(tester, f),
    ];
    expect(tiles, hasLength(8));
    expect(tiles.map((r) => r.left).toSet(), hasLength(2));
    expect(tiles.first.left, greaterThan(lastPhoto.right));
    expect(tiles.last.right, closeTo(next.right, 0.5));
    expect(tiles.last.bottom, lessThan(next.top));
    expect(looks(tester).maxScrollExtent, 0, reason: 'no scrolling needed');
  });

  testWidgets('Look: more than 8 scroll, with a bar while touched', (
    tester,
  ) async {
    final presets = PhotoFilter.presets;
    await pumpScreen(
      tester,
      FilterScreen(
        photoPaths: photos,
        imageFor: image,
        filters: presets,
        initial: presets.last,
        onNext: (_) {},
        onStartOver: () {},
      ),
    );
    await tester.pump();
    final position = looks(tester);
    expect(position.maxScrollExtent, greaterThan(100));
    final panel = tester.getRect(find.byKey(const Key('look-panel')));
    final chosen = look(tester, presets.last);
    expect(chosen.top, greaterThanOrEqualTo(panel.top), reason: 'in view');
    expect(chosen.bottom, lessThanOrEqualTo(panel.bottom));

    bool? bar() =>
        tester.widget<RawScrollbar>(find.byType(RawScrollbar)).thumbVisibility;
    expect(bar(), isFalse);
    final finger = await tester.startGesture(panel.center);
    await tester.pump();
    expect(bar(), isTrue);
    for (var i = 0; i < 10; i++) {
      await finger.moveBy(const Offset(0, -80));
    }
    await finger.up();
    await tester.pumpAndSettle();
    expect(position.pixels, closeTo(position.maxScrollExtent, 0.5));
    await tester.pump(const Duration(seconds: 2));
    expect(bar(), isFalse);
  });

  testWidgets('Selection: 7 frames on one line; a tall preview', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      SelectionScreen(
        photoPaths: photos,
        catalog: TemplateCatalog([
          for (var n = 1; n <= 7; n++)
            FrameTemplate(
              asset: 'assets/templates/photo_frame_vertical_0$n.png',
              layout: FrameLayout.strip2x4,
              designNumber: n,
              colour: const Color(0xFF162D3E),
            ),
        ]),
        imageFor: image,
        buildPreview: (_, _) async => tinyImage(),
        onNext: (_) {},
        onBack: (_) {},
        onStartOver: () {},
      ),
    );
    expectStartOver(tester);
    final swatches = rects(tester, find.byType(FrameSwatch));
    expect(swatches.map((r) => r.top).toSet(), hasLength(1));
    expect(
      tester.getSize(find.byKey(const Key('selection-preview'))).height,
      greaterThanOrEqualTo(590),
    );
  });

  testWidgets('Print: a tall preview', (tester) async {
    await pumpScreen(
      tester,
      PrintScreen(
        buildSheet: () async => tinyImage(),
        printSheet: (_, _, _) async {},
        onBack: () {},
        onStartOver: () {},
        previewFull: true,
      ),
    );
    expectStartOver(tester);
    expect(
      tester.getSize(find.byKey(const Key('print-preview'))).height,
      greaterThanOrEqualTo(740),
    );
  });

  // Taller screens, in points: the user's iPad (2388×1668 px) and a 4:3 iPad.
  for (final size in const [Size(1194, 834), Size(1366, 1024)]) {
    final k = size.width / 1920; // screen pixels per canvas pixel

    testWidgets('Look on $size: bigger tiles, photos unchanged', (
      tester,
    ) async {
      await pumpScreen(
        tester,
        FilterScreen(
          photoPaths: photos,
          imageFor: image,
          onNext: (_) {},
          onStartOver: () {},
        ),
        size: size,
      );
      final photo = tester.getSize(
        find.byKey(const ValueKey('look-photo-p4.jpg')),
      );
      expect(photo.width, closeTo(620, 0.5)); // getSize: canvas pixels
      final tiles = [for (final f in PhotoFilter.presets) look(tester, f)];
      expect(tiles.first.width / k, greaterThan(180));
      expect(tiles.map((r) => r.left).toSet(), hasLength(2));
      expect(
        tiles.first.left,
        greaterThan(
          tester.getRect(find.byKey(const ValueKey('look-photo-p4.jpg'))).right,
        ),
      );
    });

    testWidgets('Selection and Print fit on $size', (tester) async {
      await pumpScreen(
        tester,
        SelectionScreen(
          photoPaths: photos,
          catalog: TemplateCatalog([
            for (var n = 1; n <= 7; n++)
              FrameTemplate(
                asset: 'assets/templates/photo_frame_vertical_0$n.png',
                layout: FrameLayout.strip2x4,
                designNumber: n,
                colour: const Color(0xFF162D3E),
              ),
          ]),
          imageFor: image,
          buildPreview: (_, _) async => tinyImage(),
          onNext: (_) {},
          onBack: (_) {},
          onStartOver: () {},
        ),
        size: size,
      );
      // Bigger template circles, wrapping to a second line.
      final swatches = rects(tester, find.byType(FrameSwatch));
      expect(swatches.first.width / k, closeTo(120, 0.5));
      expect(swatches.map((r) => r.top).toSet(), hasLength(2));
      await pumpScreen(
        tester,
        PrintScreen(
          buildSheet: () async => tinyImage(),
          printSheet: (_, _, _) async {},
          onBack: () {},
          onStartOver: () {},
          previewFull: true,
        ),
        size: size,
      );
      expect(
        tester.getSize(find.byKey(const Key('print-preview'))).height,
        greaterThan(740),
      );
    });
  }

  testWidgets('the cap fits Start Over in the built-in font', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: ThemedButton(
            label: 'Start Over',
            back: true,
            onPressed: () {},
          ),
        ),
      ),
    );
    expect(
      tester.getSize(find.byType(ThemedButton)).width,
      lessThanOrEqualTo(StartOverBar.maxButtonWidth),
    );
  });
}
