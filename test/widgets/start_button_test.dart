import 'package:flutter_photobooth/widgets/start_button.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Widget app(Widget child) => MaterialApp(
    home: Scaffold(body: Center(child: child)),
  );

  testWidgets('tap calls onPressed; label shown; default 760×140', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(
      app(StartButton(label: 'START', onPressed: () => taps++)),
    );
    expect(find.text('START'), findsOneWidget);
    expect(tester.getSize(find.byType(StartButton)), const Size(760, 140));
    await tester.tap(find.byType(StartButton));
    expect(taps, 1);
    expect(find.bySemanticsLabel('START'), findsOneWidget);
  });

  testWidgets('disabled: half opacity, no tap', (tester) async {
    await tester.pumpWidget(
      app(const StartButton(label: 'START', onPressed: null)),
    );
    expect(tester.widget<Opacity>(find.byType(Opacity)).opacity, 0.5);
    await tester.tap(find.text('START'), warnIfMissed: false);
  });
}
