import 'package:material_ui/material_ui.dart';
import 'package:flutter_photobooth/widgets/design_canvas.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final screen in const [Size(1920, 1080), Size(1366, 1024)]) {
    testWidgets('child always gets 1920×1080 design pixels on $screen', (
      tester,
    ) async {
      tester.view.physicalSize = screen;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      const key = Key('content');
      await tester.pumpWidget(
        const MaterialApp(
          home: DesignCanvas(child: SizedBox.expand(key: key)),
        ),
      );

      expect(tester.getSize(find.byKey(key)), DesignCanvas.size);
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
