import 'dart:typed_data';

import 'package:flutter_photobooth/theme/theme_art.dart';
import 'package:flutter_photobooth/widgets/icon_motion.dart';
import 'package:flutter_photobooth/widgets/start_button.dart';
import 'package:flutter_photobooth/widgets/step_selector.dart';
import 'package:flutter_photobooth/widgets/themed_button.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/fake_bundle.dart';

void main() {
  final picture = MemoryImage(Uint8List.fromList(frameImage(60, 60)));
  late int taps;
  setUp(() => taps = 0);

  Future<void> pump(
    WidgetTester tester,
    Widget child, {
    IconMotion motion = IconMotion.swing,
  }) => tester.pumpWidget(
    ThemeArtScope(
      art: ThemeArt(
        titleBackground: ThemeArt.builtIn.titleBackground,
        instructions: ThemeArt.builtIn.instructions,
        forwardIcon: picture,
        forwardMotion: motion,
        stepper: picture,
        stepperMotion: motion,
      ),
      child: MaterialApp(
        home: Scaffold(body: Center(child: child)),
      ),
    ),
  );

  double progress(WidgetTester tester) =>
      tester.widget<MovingIcon>(find.byType(MovingIcon).last).animation.value;

  testWidgets('plays, then acts after a short wait; extra taps ignored', (
    tester,
  ) async {
    await pump(tester, ThemedButton(label: 'Next', onPressed: () => taps++));
    await tester.tap(find.text('Next'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(progress(tester), closeTo(0.5, 0.01));
    expect(taps, 0);
    await tester.tap(find.text('Next'));
    await tester.pump(const Duration(milliseconds: 101));
    expect(taps, 1);
    await tester.pumpAndSettle();
    expect(taps, 1);
  });

  testWidgets('no wait: instant, a still icon, or no icon (back)', (
    tester,
  ) async {
    Future<void> tapNow(ThemedButton button, IconMotion motion) async {
      taps = 0;
      await pump(tester, button, motion: motion);
      await tester.tap(find.byType(ThemedButton));
      expect(taps, 1);
      await tester.pumpAndSettle();
    }

    void tap() => taps++;
    await tapNow(
      ThemedButton(label: 'Capture', instant: true, onPressed: tap),
      IconMotion.spin,
    );
    await tapNow(ThemedButton(label: 'Next', onPressed: tap), IconMotion.none);
    await tapNow(
      ThemedButton(label: 'Back', back: true, onPressed: tap),
      IconMotion.spin,
    );
  });

  testWidgets('leaving the screen while waiting drops the tap', (tester) async {
    await pump(tester, ThemedButton(label: 'Next', onPressed: () => taps++));
    await tester.tap(find.text('Next'));
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    expect(taps, 0);
  });

  testWidgets('a popup opened while waiting drops the tap', (tester) async {
    await pump(tester, ThemedButton(label: 'Next', onPressed: () => taps++));
    await tester.tap(find.text('Next'));
    await tester.pump();
    showDialog<void>(
      context: tester.element(find.text('Next')),
      builder: (_) => const Dialog(child: Text('popup')),
    );
    await tester.pumpAndSettle();
    expect(find.text('popup'), findsOneWidget);
    expect(taps, 0);
  });

  testWidgets('START waits too', (tester) async {
    await pump(tester, StartButton(label: 'START', onPressed: () => taps++));
    await tester.tap(find.byType(StartButton));
    await tester.pump(const Duration(milliseconds: 300));
    expect(taps, 0);
    await tester.pump(const Duration(milliseconds: 101));
    expect(taps, 1);
    await tester.pumpAndSettle();
  });

  testWidgets('the stepper art moves and counts at once', (tester) async {
    final values = <int>[];
    await pump(tester, StepSelector(value: 2, step: 1, onChanged: values.add));
    await tester.tap(find.bySemanticsLabel('Increase'));
    expect(values, [3]);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(progress(tester), closeTo(0.5, 0.01));
    await tester.tap(find.bySemanticsLabel('Increase'));
    expect(values, [3, 3], reason: 'quick taps all count');
    await tester.pumpAndSettle();
  });

  testWidgets('every motion starts and ends in place', (tester) async {
    for (final motion in IconMotion.values) {
      for (final t in [0.0, 1.0]) {
        await tester.pumpWidget(
          Center(
            child: MovingIcon(
              motion: motion,
              animation: AlwaysStoppedAnimation(t),
              child: const SizedBox(key: Key('icon'), width: 40, height: 40),
            ),
          ),
        );
        final rect = tester.getRect(find.byKey(const Key('icon')));
        expect(rect.center.dx, closeTo(400, 0.01), reason: '$motion $t');
        expect(rect.center.dy, closeTo(300, 0.01), reason: '$motion $t');
      }
    }
  });
}
