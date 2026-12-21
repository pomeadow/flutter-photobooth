import 'dart:typed_data';

import 'package:flutter_photobooth/theme/app_palette.dart';
import 'package:flutter_photobooth/theme/app_theme.dart';
import 'package:flutter_photobooth/theme/theme_art.dart';
import 'package:flutter_photobooth/widgets/badge_label.dart';
import 'package:flutter_photobooth/widgets/camera_timer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/fake_bundle.dart';

void main() {
  testWidgets("big outlined number, whatever the theme's colours", (
    tester,
  ) async {
    await tester.pumpWidget(
      PaletteScope(
        palette: AppPalette.fromBase(
          red: const Color(0xFFFFFFFF),
          gold: const Color(0xFFFFFFFF),
          background: const Color(0xFFFFFFFF),
        ),
        child: ThemeArtScope(
          art: ThemeArt(
            timer: MemoryImage(Uint8List.fromList(frameImage(474, 720))),
            instructions: ThemeArt.builtIn.instructions,
          ),
          child: const MaterialApp(
            home: Center(child: CameraTimer(seconds: 10, height: 220)),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final style = tester.widget<Text>(find.text('10')).style!;
    expect(style.fontSize, 110);
    expect(style.color, AppText.onArt(10).color);
    expect(style.shadows!.first.color, AppText.onArt(10).shadows!.first.color);
    expect(find.byType(BadgeLabel), findsNothing);
  });

  testWidgets('built-in look (no timer art): the same outlined number', (
    tester,
  ) async {
    expect(ThemeArt.builtIn.timer, isNull);
    await tester.pumpWidget(
      const MaterialApp(
        home: Center(child: CameraTimer(seconds: 5, height: 220)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(BadgeLabel), findsNothing);
    expect(find.byType(Image), findsNothing);
    final style = tester.widget<Text>(find.text('5')).style!;
    expect(style.fontSize, 110);
    expect(style.color, AppText.onArt(10).color);
  });
}
