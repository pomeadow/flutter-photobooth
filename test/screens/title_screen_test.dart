import 'package:flutter/gestures.dart';
import 'package:flutter_photobooth/screens/title_screen.dart';
import 'package:flutter_photobooth/theme/theme_art.dart';
import 'package:flutter_photobooth/widgets/design_canvas.dart';
import 'package:flutter_photobooth/widgets/tree_start_button.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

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
          start: AssetImage(ThemeArt.startAsset),
          timer: AssetImage(ThemeArt.timerAsset),
          counter: AssetImage(ThemeArt.counterAsset),
          stepper: AssetImage(ThemeArt.stepperAsset),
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

  testWidgets('START trees sit bottom-centre, 80 px above the bottom', (
    tester,
  ) async {
    await tester.pumpWidget(MaterialApp(home: TitleScreen(onStart: () {})));
    final button = tester.getRect(find.byType(TreeStartButton));
    expect(button.size.width, 760);
    expect(button.size.height, closeTo(760 / TreeStartButton.aspectRatio, 0.5));
    expect(button.center.dx, closeTo(960, 0.5));
    expect(button.bottom, closeTo(1080 - 80, 0.5));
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
}
