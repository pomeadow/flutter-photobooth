import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_photobooth/theme/app_palette.dart';
import 'package:flutter_photobooth/widgets/pin_pad.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Future<void> typePin(WidgetTester tester, String pin) async {
  for (final d in pin.split('')) {
    await tester.tap(find.bySemanticsLabel(d));
    await tester.pump();
  }
}

int filledDots(WidgetTester tester) => [
  for (var i = 0; i < 6; i++)
    tester.widget<Container>(find.byKey(Key('pin-dot-$i'))).decoration,
].where((d) => (d! as BoxDecoration).color != null).length;

void main() {
  late List<String> submitted;
  late String? Function(String) answer;
  late int cancels;

  setUp(() {
    submitted = [];
    answer = (_) => null;
    cancels = 0;
  });

  Future<void> pumpPad(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: PinPad(
              title: 'Admin PIN',
              onSubmit: (pin) {
                submitted.add(pin);
                return answer(pin);
              },
              onCancel: () => cancels++,
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('dots fill as digits are typed; digits are never shown', (
    tester,
  ) async {
    await pumpPad(tester);
    await typePin(tester, '123');
    expect(filledDots(tester), 3);
    expect(find.text('123'), findsNothing);

    await tester.tap(find.bySemanticsLabel('Delete'));
    await tester.pump();
    expect(filledDots(tester), 2);
    expect(submitted, isEmpty);
  });

  testWidgets('the 6th digit submits; an error shows and the pad clears', (
    tester,
  ) async {
    answer = (_) => 'Wrong PIN — 4 tries left';
    await pumpPad(tester);
    await typePin(tester, '120000');
    await tester.pump();
    expect(submitted, ['120000']);
    expect(find.text('Wrong PIN — 4 tries left'), findsOneWidget);
    expect(filledDots(tester), 0);

    // Typing again clears the message.
    await typePin(tester, '1');
    expect(find.text('Wrong PIN — 4 tries left'), findsNothing);
  });

  testWidgets('keyboard: digits, backspace, escape', (tester) async {
    await pumpPad(tester);
    for (final key in [
      LogicalKeyboardKey.digit4,
      LogicalKeyboardKey.digit2,
      LogicalKeyboardKey.backspace,
      LogicalKeyboardKey.digit7,
    ]) {
      await tester.sendKeyEvent(key);
    }
    await tester.pump();
    expect(filledDots(tester), 2);
    for (final key in [
      LogicalKeyboardKey.digit1,
      LogicalKeyboardKey.digit1,
      LogicalKeyboardKey.digit1,
      LogicalKeyboardKey.digit1,
    ]) {
      await tester.sendKeyEvent(key);
    }
    await tester.pump();
    expect(submitted, ['471111']);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    expect(cancels, 1);
  });

  testWidgets('Cancel', (tester) async {
    await pumpPad(tester);
    await tester.tap(find.bySemanticsLabel('Cancel'));
    expect(cancels, 1);
  });

  testWidgets('showPinPad: true when accepted, false when cancelled', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) {
            context = c;
            return const SizedBox();
          },
        ),
      ),
    );

    var result = showPinPad(
      context,
      title: 'PIN',
      onSubmit: (pin) => pin == '111111' ? null : 'No',
    );
    await tester.pumpAndSettle();
    await typePin(tester, '222222');
    await tester.pump();
    expect(find.text('No'), findsOneWidget);
    await typePin(tester, '111111');
    await tester.pumpAndSettle();
    expect(await result, isTrue);
    expect(find.byType(PinPad), findsNothing);

    result = showPinPad(context, title: 'PIN', onSubmit: (_) => null);
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Cancel'));
    await tester.pumpAndSettle();
    expect(await result, isFalse);
  });

  testWidgets('showPinPad keeps the built-in colours under any theme', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final pack = AppPalette.fromBase(
      red: const Color(0xFFFFF59D), // pale yellow
      gold: const Color(0xFF00FFFF),
      background: const Color(0xFF000000),
    );
    late BuildContext context;
    await tester.pumpWidget(
      PaletteScope(
        palette: pack,
        child: MaterialApp(
          home: Builder(
            builder: (c) {
              context = c;
              return const SizedBox();
            },
          ),
        ),
      ),
    );

    unawaited(showPinPad(context, title: 'PIN', onSubmit: (_) => null));
    await tester.pumpAndSettle();
    final pad = tester.element(find.byType(PinPad));
    expect(AppPalette.of(pad).red, AppPalette.christmas.red);
    expect(
      tester.widget<Dialog>(find.byType(Dialog)).backgroundColor,
      AppPalette.christmas.background,
    );
  });
}
