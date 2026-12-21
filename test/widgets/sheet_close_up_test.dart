import 'dart:ui' as ui;

import 'package:flutter_photobooth/screens/print_screen.dart';
import 'package:flutter_photobooth/widgets/sheet_close_up.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  ui.Image sheet() {
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawPaint(Paint());
    return recorder.endRecording().toImageSync(1200, 1800);
  }

  for (final full in [true, false]) {
    testWidgets('print screen: tap → close-up of the '
        '${full ? 'whole sheet' : 'left strip'}, drag, close', (tester) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: PrintScreen(
            previewFull: full,
            buildSheet: () async => sheet(),
            printSheet: (_, _, _) async {},
            onBack: () {},
            onStartOver: () {},
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(find.byType(SheetCloseUp), findsNothing);

      await tester.tap(find.byIcon(Icons.zoom_in));
      await tester.pump();
      final image = find.byKey(const Key('close-up-image'));
      const scale = SheetCloseUp.scale;
      expect(
        tester.getSize(image),
        Size((full ? 1200 : 600) * scale, 1800 * scale),
      );
      await tester.dragFrom(const Offset(960, 600), const Offset(0, -900));
      await tester.pumpAndSettle();
      expect(tester.getRect(image).bottom, closeTo(1080, 0.5));
      expect(find.byType(SheetCloseUp), findsOneWidget, reason: 'not a tap');

      await tester.tapAt(const Offset(960, 500));
      await tester.pump();
      expect(find.byType(SheetCloseUp), findsNothing);

      await tester.tap(find.byType(CloseUpPreview));
      await tester.pump();
      await tester.tap(find.text('Close'));
      await tester.pump();
      expect(find.byType(SheetCloseUp), findsNothing);
    });
  }
}
