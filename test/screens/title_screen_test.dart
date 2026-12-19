import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter_photobooth/screens/title_screen.dart';
import 'package:flutter_photobooth/theme/theme_art.dart';
import 'package:flutter_photobooth/widgets/design_canvas.dart';
import 'package:flutter_photobooth/widgets/start_button.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/fake_bundle.dart' show frameImage;

void main() {
  setUp(() {
    final view = TestWidgetsFlutterBinding.ensureInitialized()
        .platformDispatcher
        .views
        .first;
    view
      ..physicalSize = const Size(1920, 1080)
      ..devicePixelRatio = 1;
  });
  tearDown(() {
    TestWidgetsFlutterBinding.ensureInitialized().platformDispatcher.views.first
        .reset();
  });

  testWidgets('tapping START calls onStart', (tester) async {
    var starts = 0;
    await tester.pumpWidget(
      MaterialApp(home: TitleScreen(onStart: () => starts++)),
    );
    await tester.tap(find.text('START'));
    expect(starts, 1);
  });

  testWidgets('uses the solid background', (tester) async {
    await tester.pumpWidget(MaterialApp(home: TitleScreen(onStart: () {})));
    expect(
      tester.widget<DesignCanvas>(find.byType(DesignCanvas)).background,
      AppBackgrounds.solid,
    );
  });

  testWidgets('uses the theme pack background', (tester) async {
    const bg = AppBackground([BackgroundVariant('assets/ui/x.png', 16 / 9)]);
    await tester.pumpWidget(
      ThemeArtScope(
        art: const ThemeArt(
          titleBackground: bg,
          timer: AssetImage(ThemeArt.timerAsset),
          instructions: AssetImage('assets/ui/missing.png'),
        ),
        child: MaterialApp(home: TitleScreen(onStart: () {})),
      ),
    );
    expect(
      tester.widget<DesignCanvas>(find.byType(DesignCanvas)).background,
      same(bg),
    );
    // The missing image must not break the screen.
    await tester.pump();
    expect(find.text('START'), findsOneWidget);
  });

  testWidgets('START (ribbon) bottom-centre, 80 px above the bottom', (
    tester,
  ) async {
    await tester.pumpWidget(MaterialApp(home: TitleScreen(onStart: () {})));
    expect(find.byKey(const Key('start-image')), findsNothing);
    final button = tester.getRect(find.byType(StartButton));
    expect(button.size, const Size(640, 120));
    expect(button.center.dx, closeTo(960, 0.5));
    expect(button.bottom, closeTo(1080 - 80, 0.5));
  });

  testWidgets('instructions: centred in the space above START', (tester) async {
    await tester.pumpWidget(MaterialApp(home: TitleScreen(onStart: () {})));
    final image = find.byKey(const Key('instructions'));
    expect(
      (tester.widget<Image>(image).image as ResizeImage).imageProvider,
      ThemeArt.builtIn.instructions,
    );
    // The area the picture is centred in: 40 px from the canvas edges and
    // from START.
    final area = tester.getRect(
      find.ancestor(of: image, matching: find.byType(Center)).first,
    );
    final button = tester.getRect(find.byType(StartButton));
    const m = TitleScreen.margin;
    expect(area, Rect.fromLTRB(m, m, 1920 - m, button.top - m));
    expect(button.bottom, 1080 - TitleScreen.startBottom);
    expect(find.bySemanticsLabel(RegExp('^How it works')), findsOneWidget);
  });

  testWidgets('null onStart disables START', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: TitleScreen(onStart: null)),
    );
    await tester.tap(find.text('START'), warnIfMissed: false);
    expect(find.byType(Opacity), findsOneWidget);
  });

  group('admin corner', () {
    testWidgets('holding the top-left corner 3 s calls onAdmin', (
      tester,
    ) async {
      var admins = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: TitleScreen(onStart: () {}, onAdmin: () => admins++),
        ),
      );
      final corner = tester.getRect(find.byKey(const Key('admin-corner')));
      expect(corner, const Rect.fromLTWH(0, 0, 200, 200));

      // A short hold (or a tap) does nothing.
      var gesture = await tester.startGesture(const Offset(50, 50));
      await tester.pump(const Duration(seconds: 2));
      await gesture.up();
      await tester.pump();
      expect(admins, 0);

      gesture = await tester.startGesture(const Offset(50, 50));
      await tester.pump(const Duration(milliseconds: 3100));
      await gesture.up();
      await tester.pump();
      expect(admins, 1);
    });

    for (final kind in [PointerDeviceKind.mouse, PointerDeviceKind.touch]) {
      testWidgets('$kind: a ring fills while holding; wobbles are fine', (
        tester,
      ) async {
        var admins = 0;
        await tester.pumpWidget(
          MaterialApp(
            home: TitleScreen(onStart: () {}, onAdmin: () => admins++),
          ),
        );
        final ring = find.byKey(const Key('admin-corner-ring'));
        final gesture = await tester.startGesture(
          const Offset(60, 60),
          kind: kind,
        );
        await tester.pump(const Duration(milliseconds: 400));
        expect(ring, findsNothing, reason: 'hidden for the first 0.5 s');
        await gesture.moveBy(const Offset(40, 30)); // > touch slop
        await tester.pump(const Duration(milliseconds: 1000));
        expect(ring, findsOneWidget);
        await tester.pump(const Duration(milliseconds: 1700));
        expect(admins, 1);
        expect(ring, findsNothing, reason: 'reset after firing');
        await gesture.up();
        await tester.pump();
        expect(admins, 1);
      });
    }

    testWidgets('leaving the corner cancels the hold', (tester) async {
      var admins = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: TitleScreen(onStart: () {}, onAdmin: () => admins++),
        ),
      );
      final gesture = await tester.startGesture(const Offset(60, 60));
      await tester.pump(const Duration(seconds: 1));
      await gesture.moveTo(const Offset(400, 400));
      await tester.pump(const Duration(seconds: 3));
      expect(admins, 0);
      expect(find.byKey(const Key('admin-corner-ring')), findsNothing);
      await gesture.up();
    });

    testWidgets('no corner without onAdmin; START still works', (tester) async {
      var starts = 0;
      await tester.pumpWidget(
        MaterialApp(home: TitleScreen(onStart: () => starts++)),
      );
      expect(find.byKey(const Key('admin-corner')), findsNothing);
      await tester.tap(find.text('START'));
      expect(starts, 1);
    });
  });

  group('START from the theme', () {
    Widget themed(ThemeArt art, {VoidCallback? onStart}) => ThemeArtScope(
      art: art,
      child: MaterialApp(home: TitleScreen(onStart: onStart ?? () {})),
    );

    testWidgets('a pack word on the ribbon', (tester) async {
      await tester.pumpWidget(
        themed(
          const ThemeArt(
            titleBackground: AppBackgrounds.solid,
            timer: AssetImage(ThemeArt.timerAsset),
            instructions: AssetImage(ThemeArt.instructionsAsset),
            startLabel: 'BEGIN',
          ),
        ),
      );
      expect(find.text('BEGIN'), findsOneWidget);
      expect(find.text('START'), findsNothing);
    });

    testWidgets('a pack picture replaces the ribbon and is tappable', (
      tester,
    ) async {
      var taps = 0;
      final picture = MemoryImage(Uint8List.fromList(frameImage(1600, 400)));
      await tester.pumpWidget(
        themed(
          ThemeArt(
            titleBackground: AppBackgrounds.solid,
            timer: const AssetImage(ThemeArt.timerAsset),
            instructions: const AssetImage(ThemeArt.instructionsAsset),
            start: picture,
            startLabel: 'BEGIN',
          ),
          onStart: () => taps++,
        ),
      );
      // Decode the picture for real (the test clock never would).
      await tester.runAsync(
        () => precacheImage(picture, tester.element(find.byType(TitleScreen))),
      );
      await tester.pump();
      expect(find.byKey(const Key('start-image')), findsOneWidget);
      expect(find.text('BEGIN'), findsNothing, reason: 'the art has the word');
      expect(find.bySemanticsLabel('BEGIN'), findsOneWidget);
      final rect = tester.getRect(find.byType(StartButton));
      expect(rect.width, lessThanOrEqualTo(StartButton.imageSize.width));
      expect(rect.height, lessThanOrEqualTo(StartButton.imageSize.height));
      await tester.tap(find.byType(StartButton));
      expect(taps, 1);
    });
  });
}
