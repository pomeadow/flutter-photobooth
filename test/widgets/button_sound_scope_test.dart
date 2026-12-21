import 'dart:typed_data';

import 'package:flutter_photobooth/services/sound_service.dart';
import 'package:flutter_photobooth/widgets/button_sound_scope.dart';
import 'package:flutter_photobooth/widgets/selectable_image.dart';
import 'package:flutter_photobooth/widgets/start_button.dart';
import 'package:flutter_photobooth/widgets/step_selector.dart';
import 'package:flutter_photobooth/widgets/themed_button.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late List<ButtonSound> played;

  Future<void> pump(WidgetTester tester, Widget child, {bool scope = true}) {
    played = [];
    return tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: scope
                ? ButtonSoundScope(onPlay: played.add, child: child)
                : child,
          ),
        ),
      ),
    );
  }

  testWidgets('each button kind plays its own sound, at the tap', (
    tester,
  ) async {
    await pump(
      tester,
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ThemedButton(label: 'Next', onPressed: () {}),
          ThemedButton(label: 'Back', back: true, onPressed: () {}),
          StepSelector(value: 2, max: 5, onChanged: (_) {}),
        ],
      ),
    );
    await tester.tap(find.text('Next'));
    await tester.tap(find.text('Back'));
    await tester.tap(find.bySemanticsLabel('Increase'));
    await tester.tap(find.bySemanticsLabel('Decrease'));
    expect(played, [
      ButtonSound.forward,
      ButtonSound.back,
      ButtonSound.stepper,
      ButtonSound.stepper,
    ]);
    await tester.pumpAndSettle();
  });

  testWidgets('photos and swatches play the select sound, both ways; '
      'a button can take it too', (tester) async {
    var taps = 0;
    final photo = MemoryImage(Uint8List(0));
    await pump(
      tester,
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SelectableImage(image: photo, selected: false, onTap: () => taps++),
          FrameSwatch(
            swatch: null,
            fallbackColor: Colors.blue,
            selected: true,
            onTap: () => taps++,
          ),
          ThemedButton(
            label: 'Select all',
            sound: ButtonSound.select,
            instant: true,
            onPressed: () => taps++,
          ),
        ],
      ),
    );
    await tester.tap(find.byType(SelectableImage));
    await tester.tap(find.byType(FrameSwatch));
    await tester.tap(find.text('Select all'));
    expect(taps, 3);
    expect(played, List.filled(3, ButtonSound.select));
  });

  testWidgets('START plays its own sound', (tester) async {
    await pump(tester, StartButton(label: 'START', onPressed: () {}));
    await tester.tap(find.byType(StartButton));
    expect(played, [ButtonSound.start]);
    await tester.pumpAndSettle();
  });

  testWidgets('disabled buttons are silent', (tester) async {
    await pump(
      tester,
      const Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ThemedButton(label: 'Next', onPressed: null),
          StartButton(label: 'START', onPressed: null),
        ],
      ),
    );
    await tester.tap(find.text('Next'), warnIfMissed: false);
    await tester.tap(find.byType(StartButton), warnIfMissed: false);
    expect(played, isEmpty);
  });

  testWidgets('no scope: silent, no error', (tester) async {
    await pump(
      tester,
      ThemedButton(label: 'Next', onPressed: () {}),
      scope: false,
    );
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
