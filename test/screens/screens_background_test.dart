import 'dart:typed_data';

import 'package:flutter_photobooth/config/templates.dart';
import 'package:flutter_photobooth/screens/filter_screen.dart';
import 'package:flutter_photobooth/screens/print_screen.dart';
import 'package:flutter_photobooth/screens/selection_screen.dart';
import 'package:flutter_photobooth/screens/share_screen.dart';
import 'package:flutter_photobooth/theme/theme_art.dart';
import 'package:flutter_photobooth/widgets/design_canvas.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/app_font.dart';
import 'selection_screen_test.dart' show kTransparentImage, tinyImage;

/// A theme's `background_screens` picture, the same on every screen after the
/// camera.
void main() {
  setUpAll(loadAppFont);

  const background = AppBackground([
    BackgroundVariant('assets/ui/background_transparent.png', 16 / 9),
  ]);
  const photos = ['p1.jpg', 'p2.jpg', 'p3.jpg', 'p4.jpg'];
  ImageProvider image(String _) =>
      MemoryImage(Uint8List.fromList(kTransparentImage));

  final screens = <String, Widget Function()>{
    'look': () => FilterScreen(
      photoPaths: photos,
      imageFor: image,
      onNext: (_) {},
      onStartOver: () {},
    ),
    'selection': () => SelectionScreen(
      photoPaths: photos,
      catalog: TemplateCatalog([
        const FrameTemplate(
          asset: 'assets/templates/photo_frame_vertical_01.png',
          layout: FrameLayout.strip2x4,
          designNumber: 1,
          colour: Color(0xFF162D3E),
        ),
      ]),
      imageFor: image,
      buildPreview: (_, _) async => tinyImage(),
      onNext: (_) {},
      onStartOver: () {},
    ),
    'print': () => PrintScreen(
      buildSheet: () async => tinyImage(),
      printSheet: (_, _, _) async {},
      onBack: () {},
      onStartOver: () {},
    ),
    'share': () => ShareScreen(printed: true, onDone: () {}),
  };

  for (final MapEntry(key: name, value: screen) in screens.entries) {
    testWidgets('$name: the theme\'s picture, or plain without one', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      AppBackground? shown() =>
          tester.widget<DesignCanvas>(find.byType(DesignCanvas)).background;

      await tester.pumpWidget(MaterialApp(home: screen()));
      await tester.pump();
      expect(shown(), isNull);

      await tester.pumpWidget(
        ThemeArtScope(
          art: ThemeArt(
            titleBackground: ThemeArt.builtIn.titleBackground,
            screensBackground: background,
            instructions: ThemeArt.builtIn.instructions,
          ),
          child: MaterialApp(home: screen()),
        ),
      );
      await tester.pump();
      expect(shown(), background);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
