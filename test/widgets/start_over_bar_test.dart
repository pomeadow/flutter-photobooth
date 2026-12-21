import 'package:flutter_photobooth/theme/app_theme.dart';
import 'package:flutter_photobooth/widgets/start_over_bar.dart';
import 'package:flutter_photobooth/widgets/themed_button.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late int startOvers;

  Future<void> pumpBar(WidgetTester tester, {bool enabled = true}) async {
    startOvers = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StartOverBar(
            onStartOver: enabled ? () => startOvers++ : null,
            child: const SizedBox(width: double.infinity, height: 100),
          ),
        ),
      ),
    );
  }

  Future<void> ask(WidgetTester tester) async {
    await tester.tap(find.text('Start Over'));
    await tester.pumpAndSettle();
    expect(find.text(StartOverBar.question), findsOneWidget);
    expect(startOvers, 0, reason: 'asks first');
  }

  testWidgets('confirming starts over, once', (tester) async {
    await pumpBar(tester);
    await ask(tester);
    await tester.tap(find.byKey(const Key('confirm-start-over')));
    await tester.pumpAndSettle();
    expect(startOvers, 1);
    expect(find.text(StartOverBar.question), findsNothing);
  });

  testWidgets('Keep going and a tap outside change nothing', (tester) async {
    await pumpBar(tester);
    await ask(tester);
    await tester.tap(find.text('Keep going'));
    await tester.pumpAndSettle();
    expect(find.text(StartOverBar.question), findsNothing);

    await ask(tester);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(find.text(StartOverBar.question), findsNothing);
    expect(startOvers, 0);
  });

  testWidgets('the popup is scaled like the screen; compact buttons', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1920, 1080);
    await pumpBar(tester);
    await ask(tester);
    final keepGoing = find.ancestor(
      of: find.text('Keep going'),
      matching: find.byType(ThemedButton),
    );
    final full = tester.getRect(keepGoing);
    // Compact: lower than a regular button's padding plus its text (not a
    // fixed number, so the compact text size can change).
    expect(
      full.height,
      lessThan(
        ThemedButtonSize.regular.padding.vertical + AppText.button.fontSize!,
      ),
    );
    tester.view.physicalSize = const Size(960, 540);
    await tester.pumpAndSettle();
    expect(tester.getRect(keepGoing).height, closeTo(full.height / 2, 0.5));
  });

  testWidgets('null = disabled', (tester) async {
    await pumpBar(tester, enabled: false);
    await tester.tap(find.text('Start Over'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.text(StartOverBar.question), findsNothing);
  });

  testWidgets('at the left edge, level with the row, capped in width', (
    tester,
  ) async {
    await pumpBar(tester);
    final rect = tester.getRect(
      find.ancestor(
        of: find.text('Start Over'),
        matching: find.byType(FittedBox),
      ),
    );
    expect(rect.left, 0);
    expect(rect.center.dy, closeTo(50, 0.01));
    expect(rect.width, lessThanOrEqualTo(StartOverBar.maxButtonWidth));
  });
}
