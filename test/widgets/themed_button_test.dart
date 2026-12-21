import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_photobooth/theme/app_theme.dart';
import 'package:flutter_photobooth/theme/app_palette.dart';
import 'package:flutter_photobooth/theme/theme_art.dart';
import 'package:flutter_photobooth/widgets/themed_button.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_bundle.dart';

Widget _wrap(Widget child) => MaterialApp(
  home: Scaffold(body: Center(child: child)),
);

Color? _bg(WidgetTester tester, Set<WidgetState> states) => tester
    .widget<TextButton>(find.byType(TextButton))
    .style!
    .backgroundColor!
    .resolve(states);

void main() {
  testWidgets('tapping calls onPressed', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      _wrap(ThemedButton(label: 'Next', onPressed: () => taps++)),
    );

    await tester.tap(find.text('Next'));
    expect(taps, 1);
  });

  testWidgets('state colours match py-photobooth buttons_css', (tester) async {
    await tester.pumpWidget(_wrap(ThemedButton(label: 'X', onPressed: () {})));

    expect(_bg(tester, {}), AppColors.red);
    expect(_bg(tester, {WidgetState.hovered}), AppColors.redHover);
    expect(_bg(tester, {WidgetState.pressed}), AppColors.redPressed);
  });

  testWidgets('back: background fill, red text', (tester) async {
    await tester.pumpWidget(
      _wrap(ThemedButton(label: 'Back', back: true, onPressed: () {})),
    );
    expect(_bg(tester, {}), AppColors.background);
    expect(_bg(tester, {WidgetState.pressed}), isNot(AppColors.background));
    final style = tester.widget<TextButton>(find.byType(TextButton)).style!;
    expect(style.foregroundColor!.resolve({}), AppColors.red);
    expect(style.side!.resolve({})!.color, AppColors.gold);
  });

  testWidgets('a theme sets each type\'s colours', (tester) async {
    const fill = Color(0xFF1E3A8A);
    await tester.pumpWidget(
      PaletteScope(
        palette: AppPalette.christmas.withButtons(
          forward: const ButtonOverrides(fill: fill),
        ),
        child: _wrap(ThemedButton(label: 'Next', onPressed: () {})),
      ),
    );
    expect(_bg(tester, {}), fill);
    expect(
      _bg(tester, {WidgetState.hovered}),
      AppPalette.shade(fill, AppPalette.hoverLightness),
    );
  });

  testWidgets('a theme picture: same size, tappable, only for its type', (
    tester,
  ) async {
    final picture = MemoryImage(Uint8List.fromList(frameImage(480, 160)));
    final art = ThemeArt(
      titleBackground: ThemeArt.builtIn.titleBackground,
      instructions: ThemeArt.builtIn.instructions,
      forwardButton: picture,
    );
    var taps = 0;
    for (final label in ['OK', 'A much longer label']) {
      final button = ThemedButton(label: label, onPressed: () => taps++);
      await tester.pumpWidget(_wrap(button));
      final plain = tester.getSize(find.byType(ThemedButton));

      await tester.pumpWidget(ThemeArtScope(art: art, child: _wrap(button)));
      await tester.runAsync(
        () => precacheImage(picture, tester.element(find.byType(ThemedButton))),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.byType(Image), findsOneWidget);
      expect(tester.getSize(find.byType(ThemedButton)), plain);
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }
    expect(taps, 2);

    await tester.pumpWidget(
      ThemeArtScope(
        art: art,
        child: _wrap(ThemedButton(label: 'Back', back: true, onPressed: () {})),
      ),
    );
    expect(find.byType(Image), findsNothing);
  });

  testWidgets('disabled button ignores taps', (tester) async {
    await tester.pumpWidget(
      _wrap(const ThemedButton(label: 'Next', onPressed: null)),
    );

    await tester.tap(find.text('Next'), warnIfMissed: false);
    expect(tester.widget<TextButton>(find.byType(TextButton)).enabled, isFalse);
  });

  testWidgets('compact is smaller than regular', (tester) async {
    await tester.pumpWidget(
      _wrap(
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ThemedButton(key: const Key('r'), label: 'Go', onPressed: () {}),
            ThemedButton(
              key: const Key('c'),
              label: 'Go',
              onPressed: () {},
              size: ThemedButtonSize.compact,
            ),
          ],
        ),
      ),
    );

    final regular = tester.getSize(find.byKey(const Key('r')));
    final compact = tester.getSize(find.byKey(const Key('c')));
    expect(compact.width, lessThan(regular.width));
    expect(compact.height, lessThan(regular.height));
  });
}
