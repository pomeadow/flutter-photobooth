import 'package:material_ui/material_ui.dart';
import 'package:flutter_photobooth/widgets/design_canvas.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final (screen, height) in const [
    (Size(1920, 1080), 1080.0), // 16:9 kiosk
    (Size(2560, 1600), 1200.0), // MacBook 16:10
    (Size(1194, 834), 1920 / (1194 / 834)), // the iPad, in points (~1341)
    (Size(2732, 2048), 1920 / (2732 / 2048)), // 4:3 iPad (1439.4)
    (Size(2560, 1080), 1080.0), // 21:9: side bands
    (Size(1080, 1920), 1440.0), // portrait: capped
  ]) {
    testWidgets('1920 wide, ${height.round()} high on $screen', (tester) async {
      tester.view.physicalSize = screen;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      const key = Key('content');
      late double tallness;
      await tester.pumpWidget(
        MaterialApp(
          home: DesignCanvas(
            child: Builder(
              builder: (context) {
                tallness = DesignCanvas.tallness(context);
                return const SizedBox.expand(key: key);
              },
            ),
          ),
        ),
      );

      final size = tester.getSize(find.byKey(key));
      expect(size.width, DesignCanvas.width);
      expect(size.height, closeTo(height, 0.01));
      expect(tallness, closeTo(height / 1080, 1e-9));
    });
  }

  test('each screen gets the variant closest to its shape', () {
    const bg = AppBackground([
      BackgroundVariant('wide.png', 16 / 9),
      BackgroundVariant('ipad.png', 4 / 3),
    ]);
    expect(bg.forAspectRatio(1920 / 1080).asset, 'wide.png');
    expect(bg.forAspectRatio(1366 / 1024).asset, 'ipad.png');
    expect(bg.forAspectRatio(1.6).asset, 'wide.png');
  });

  // A 16:10 MacBook: filling it would cut both sides of a 16:9 picture.
  for (final (whole, fit, alignment) in const [
    (true, BoxFit.contain, Alignment.topCenter),
    (false, BoxFit.cover, Alignment.center),
  ]) {
    testWidgets('showWhole: $whole on a 16:10 screen', (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          home: DesignCanvas(
            background: AppBackground(
              AppBackgrounds.solid.variants,
              showWhole: whole,
            ),
            child: const SizedBox(),
          ),
        ),
      );
      final image = tester.widget<Image>(find.byType(Image));
      expect(image.fit, fit);
      expect(image.alignment, alignment);
    });
  }
}
