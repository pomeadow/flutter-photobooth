import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter_photobooth/screens/print_screen.dart';
import 'package:flutter_photobooth/theme/theme_art.dart';
import 'package:flutter_photobooth/widgets/pressable.dart';
import 'package:flutter_photobooth/widgets/step_selector.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Small "sheet": left half red, right half blue. Synchronous, no engine work.
ui.Image sheetImage() {
  final recorder = ui.PictureRecorder();
  Canvas(recorder)
    ..drawRect(
      const Rect.fromLTWH(0, 0, 18, 12),
      Paint()..color = const Color(0xFFFF0000),
    )
    ..drawRect(
      const Rect.fromLTWH(18, 0, 18, 12),
      Paint()..color = const Color(0xFF0000FF),
    );
  return recorder.endRecording().toImageSync(36, 12);
}

void main() {
  late List<int> printed;
  late List<String> names;
  late List<String> nameChanges;
  late int backs;
  late int startOvers;
  late List<bool> outcomes;
  Completer<void>? gate;
  Object? printError;
  bool failSheet = false;

  /// [share] false = no GIF/QR to share → the "Sent to print" popup.
  Future<void> pumpScreen(
    WidgetTester tester, {
    bool share = true,
    bool previewFull = false,
    String name = 'Alice',
    String stepperLabel = ThemeArt.defaultStepperLabel,
  }) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    printed = [];
    names = [];
    nameChanges = [];
    backs = 0;
    startOvers = 0;
    outcomes = [];

    await tester.pumpWidget(
      ThemeArtScope(
        art: ThemeArt(
          titleBackground: ThemeArt.builtIn.titleBackground,
          instructions: ThemeArt.builtIn.instructions,
          stepperLabel: stepperLabel,
        ),
        child: MaterialApp(
          home: PrintScreen(
            buildSheet: () async {
              if (failSheet) throw Exception('decode failed');
              return sheetImage();
            },
            printSheet: (sheet, prints, name) async {
              printed.add(prints);
              names.add(name);
              if (gate != null) await gate!.future;
              if (printError != null) throw printError!;
            },
            onBack: () => backs++,
            onStartOver: () => startOvers++,
            onPrinted: share ? outcomes.add : null,
            previewFull: previewFull,
            initialName: name,
            onNameChanged: nameChanges.add,
          ),
        ),
      ),
    );
    await tester.pump();
  }

  setUp(() {
    gate = null;
    printError = null;
    failSheet = false;
  });

  bool enabled(WidgetTester tester, String label) => tester
      .widget<TextButton>(
        find.ancestor(of: find.text(label), matching: find.byType(TextButton)),
      )
      .enabled;

  testWidgets('shows title, preview and stepper starting at 1', (tester) async {
    await pumpScreen(tester);
    expect(find.text('Your photo is ready to be printed!'), findsOneWidget);
    expect(find.text('Number of prints (1 print = 2 strips)'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
    // The strip is a bare RawImage; the background's is inside an Image.
    final strips = find
        .byType(RawImage)
        .evaluate()
        .where((e) => e.findAncestorWidgetOfExactType<Image>() == null);
    expect(strips, hasLength(1));
    expect(enabled(tester, 'Print Photo'), isTrue);
  });

  testWidgets('legacy frames preview the left half (one strip)', (
    tester,
  ) async {
    await pumpScreen(tester);
    final preview = find.byKey(const Key('print-preview'));
    expect(
      find.descendant(of: preview, matching: find.byType(ClipRect)),
      findsOneWidget,
    );
    final box = tester.widget<SizedBox>(
      find.descendant(of: preview, matching: find.byType(SizedBox)).first,
    );
    expect(box.width, 18, reason: 'half of the 36 px wide sheet');
  });

  testWidgets('previewFull shows the whole sheet', (tester) async {
    await pumpScreen(tester, previewFull: true);
    final preview = find.byKey(const Key('print-preview'));
    expect(
      find.descendant(of: preview, matching: find.byType(ClipRect)),
      findsNothing,
    );
    final image = tester.widget<RawImage>(preview);
    expect(image.image!.width, 36);
    expect(image.fit, BoxFit.contain);
    final size = tester.getSize(preview);
    expect(size.width, 600);
    // Shorter than on screen: the test font makes the title and buttons
    // bigger (real_font_layout_test.dart has the real height).
    expect(size.height, greaterThan(600), reason: 'fills the panel');
  });

  testWidgets('Print sends the chosen count, then reports success', (
    tester,
  ) async {
    await pumpScreen(tester);
    await tester.tap(find.bySemanticsLabel('Increase'));
    await tester.pump();
    expect(find.text('2'), findsOneWidget);

    await tester.tap(find.text('Print Photo'));
    await tester.pumpAndSettle();
    expect(printed, [2]);
    expect(outcomes, [true]);
    expect(find.text('Sent to print'), findsNothing, reason: 'no popup');
  });

  testWidgets('the theme sets the stepper caption; empty hides it', (
    tester,
  ) async {
    await pumpScreen(tester, stepperLabel: 'How many?');
    expect(find.text('How many?'), findsOneWidget);
    expect(find.text(ThemeArt.defaultStepperLabel), findsNothing);
    await pumpScreen(tester, stepperLabel: '');
    expect(
      tester.widget<StepSelector>(find.byType(StepSelector)).label,
      isNull,
    );
  });

  testWidgets('the print count stops at 10', (tester) async {
    await pumpScreen(tester);
    for (var i = 0; i < 12; i++) {
      await tester.tap(find.bySemanticsLabel('Increase'), warnIfMissed: false);
      await tester.pump();
    }
    expect(find.text('10'), findsOneWidget);
    await tester.tap(find.text('Print Photo'));
    await tester.pumpAndSettle();
    expect(printed, [PrintScreen.maxPrints]);
  });

  testWidgets('Print is disabled while a job is being sent', (tester) async {
    await pumpScreen(tester);
    gate = Completer<void>();
    await tester.tap(find.text('Print Photo'));
    await tester.pump();
    expect(find.text('Waiting for printer...'), findsOneWidget);
    expect(enabled(tester, 'Waiting for printer...'), isFalse);
    expect(enabled(tester, 'Start Over'), isFalse);

    await tester.tap(find.text('Waiting for printer...'), warnIfMissed: false);
    expect(printed, [1], reason: 'double tap ignored');

    gate!.complete();
    await tester.pumpAndSettle();
    expect(outcomes, [true]);
  });

  testWidgets('printer error is reported, not thrown', (tester) async {
    await pumpScreen(tester);
    printError = Exception('No printer found');
    await tester.tap(find.text('Print Photo'));
    await tester.pumpAndSettle();
    expect(outcomes, [false]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('sheet failure → message, Print disabled', (tester) async {
    failSheet = true;
    await pumpScreen(tester);
    expect(find.textContaining("Couldn't make your photo"), findsOneWidget);
    expect(enabled(tester, 'Print Photo'), isFalse);
  });

  testWidgets('Back to Templates and Start Over', (tester) async {
    await pumpScreen(tester);
    await tester.tap(find.text('Back to Templates'));
    await tester.tap(find.text('Start Over'));
    await tester.pumpAndSettle();
    expect(startOvers, 0, reason: 'asks first');
    await tester.tap(find.byKey(const Key('confirm-start-over')));
    await tester.pumpAndSettle();
    expect(backs, 1);
    expect(startOvers, 1);
  });

  group('guest name', () {
    Future<void> press(WidgetTester tester, String id) async {
      await tester.tap(find.byKey(Key('key-$id')));
      await tester.pump();
    }

    testWidgets('no name → Print disabled, with a hint', (tester) async {
      await pumpScreen(tester, name: '');
      expect(find.text('Tap to type'), findsOneWidget);
      expect(enabled(tester, 'Type your name to print'), isFalse);
      expect(find.text('Print Photo'), findsNothing);
    });

    testWidgets('type on the keyboard → Done → Print sends the name', (
      tester,
    ) async {
      await pumpScreen(tester, name: '');
      await tester.tap(find.byKey(const Key('name-box')));
      await tester.pump();
      expect(find.byKey(const Key('name-entry')), findsOneWidget);
      expect(tester.takeException(), isNull, reason: 'keyboard fits');
      expect(
        tester
            .widget<Pressable>(
              find.descendant(
                of: find.byKey(const Key('key-done')),
                matching: find.byType(Pressable),
              ),
            )
            .onTap,
        isNull,
        reason: 'Done is disabled while empty',
      );

      for (final id in ['M', 'A', 'R', 'Y', 'space', 'space', 'A', 'N']) {
        await press(tester, id);
      }
      await press(tester, 'backspace');
      await press(tester, 'L');
      expect(find.text('Mary Al|'), findsOneWidget);
      await press(tester, 'done');
      expect(find.byKey(const Key('name-entry')), findsNothing);
      expect(find.text('Mary Al'), findsOneWidget);
      expect(nameChanges.last, 'Mary Al');

      expect(enabled(tester, 'Print Photo'), isTrue);
      await tester.tap(find.text('Print Photo'));
      await tester.pump();
      expect(names, ['Mary Al']);
    });

    testWidgets('a name from before (Back to Templates) is kept', (
      tester,
    ) async {
      await pumpScreen(tester, name: 'Bob');
      expect(find.text('Bob'), findsOneWidget);
      await tester.tap(find.text('Print Photo'));
      await tester.pump();
      expect(names, ['Bob']);
    });
  });

  group('nothing to share (no onPrinted) → popup, as in Python', () {
    testWidgets('success → "Sent to print", OK closes it', (tester) async {
      await pumpScreen(tester, share: false);
      await tester.tap(find.text('Print Photo'));
      await tester.pumpAndSettle();
      expect(printed, [1]);
      expect(find.text('Sent to print'), findsOneWidget);

      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.text('Sent to print'), findsNothing);
      expect(find.text('Print Photo'), findsOneWidget, reason: 'stays here');
    });

    testWidgets('every press prints again (Python behaviour)', (tester) async {
      await pumpScreen(tester, share: false);
      for (var i = 0; i < 2; i++) {
        await tester.tap(find.text('Print Photo'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
      }
      expect(printed, [1, 1]);
    });

    testWidgets('printer error shows a message instead of crashing', (
      tester,
    ) async {
      await pumpScreen(tester, share: false);
      printError = Exception('No printer found');
      await tester.tap(find.text('Print Photo'));
      await tester.pumpAndSettle();
      expect(find.textContaining("Couldn't print"), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
