import 'package:flutter/rendering.dart';
import 'package:flutter_photobooth/theme/app_palette.dart';
import 'package:flutter_photobooth/theme/app_theme.dart';
import 'package:flutter_photobooth/theme/oklch.dart';
import 'package:flutter_photobooth/widgets/badge_label.dart';
import 'package:flutter_photobooth/widgets/step_selector.dart';
import 'package:flutter_photobooth/widgets/themed_button.dart';
import 'package:flutter_photobooth/widgets/start_button.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Each channel within [steps]/255 of the other.
Matcher closeColour(Color expected, {double steps = 1}) => predicate<Color>(
  (c) =>
      (c.r - expected.r).abs() <= (steps + 0.01) / 255 &&
      (c.g - expected.g).abs() <= (steps + 0.01) / 255 &&
      (c.b - expected.b).abs() <= (steps + 0.01) / 255,
  'colour close to $expected',
);

const _blue = AppPalette(
  red: Color(0xFF1E3A8A),
  redHover: Color(0xFF2E4A9A),
  redPressed: Color(0xFF0E2A7A),
  gold: Color(0xFFC0C0C0),
  background: Color(0xFFEEF2FF),
);

void main() {
  group('toOklch', () {
    test('inverts oklch', () {
      for (final (l, c, h) in const [
        (0.48, 0.15, 22.0),
        (0.8, 0.11, 85.0),
        (0.42, 0.1, 155.0),
        (0.985, 0.008, 80.0),
      ]) {
        final back = toOklch(oklch(l, c, h));
        expect(back.l, closeTo(l, 0.005));
        expect(back.c, closeTo(c, 0.005));
        // Near-greys: 8-bit rounding moves the hue a few degrees.
        if (c > 0.05) expect(back.h, closeTo(h, 1.5));
      }
    });

    test('greys have no chroma and hue 0', () {
      final grey = toOklch(const Color(0xFF636363));
      expect(grey.l, closeTo(0.5, 0.005));
      expect(grey.c, closeTo(0, 1e-3));
      expect(grey.h, 0);
    });
  });

  group('button colours', () {
    test('follow the base colours', () {
      expect(_blue.forwardButton.fill, _blue.red);
      expect(_blue.forwardButton.hover, _blue.redHover);
      expect(_blue.forwardButton.text, _blue.gold);
      expect(_blue.backButton.fill, _blue.background);
      expect(_blue.backButton.text, _blue.red);
      expect(_blue.backButton.border, _blue.gold);
    });

    test('a red too pale for the background → back text in gold', () {
      final p = AppPalette.fromBase(
        red: const Color(0xFFFFFFFF),
        gold: AppColors.gold,
        background: AppColors.background,
      );
      expect(p.backButton.text, AppColors.gold);
      expect(AppPalette.christmas.backButton.text, AppColors.red);
    });

    test('overrides are part of the palette and survive withFont', () {
      const text = Color(0xFFFFFFFF);
      final p = _blue.withButtons(back: const ButtonOverrides(text: text));
      expect(p, isNot(_blue));
      expect(p.backButton.text, text);
      expect(p.backButton.fill, _blue.background, reason: 'not set');
      expect(p.forwardButton.text, _blue.gold);
      expect(p.withFont('X').backButton.text, text);
    });
  });

  group('AppPalette', () {
    test('christmas is today\'s AppColors', () {
      const p = AppPalette.christmas;
      expect(p.red, AppColors.red);
      expect(p.redHover, AppColors.redHover);
      expect(p.redPressed, AppColors.redPressed);
      expect(p.gold, AppColors.gold);
      expect(p.background, AppColors.background);
    });

    test('fromBase derives the same shades as step 24', () {
      final p = AppPalette.fromBase(
        red: AppColors.red,
        gold: AppColors.gold,
        background: AppColors.background,
      );
      expect(p.redHover, closeColour(AppColors.redHover, steps: 2));
      expect(p.redPressed, closeColour(AppColors.redPressed, steps: 2));
    });

    test('equality and text colour', () {
      final a = AppPalette.fromBase(
        red: _blue.red,
        gold: _blue.gold,
        background: _blue.background,
      );
      final b = AppPalette.fromBase(
        red: _blue.red,
        gold: _blue.gold,
        background: _blue.background,
      );
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a, isNot(AppPalette.christmas));
      expect(a.text.heading.color, _blue.gold);
      expect(a.text.heading.fontSize, AppText.heading.fontSize);
      expect(identical(a.text, a.text), isTrue);
    });
  });

  group('PaletteScope', () {
    testWidgets('of() falls back to christmas without a scope', (tester) async {
      late AppPalette seen;
      await tester.pumpWidget(
        Builder(
          builder: (context) {
            seen = AppPalette.of(context);
            return const SizedBox();
          },
        ),
      );
      expect(seen, AppPalette.christmas);
    });

    Widget app(AppPalette palette, Widget child) => PaletteScope(
      palette: palette,
      child: MaterialApp(
        theme: palette.theme,
        home: Scaffold(body: Center(child: child)),
      ),
    );

    testWidgets('widgets take their colours from the scope', (tester) async {
      await tester.pumpWidget(
        app(
          _blue,
          Column(
            children: [
              ThemedButton(label: 'Next', onPressed: () {}),
              const BadgeLabel.counter(taken: 3, total: 4),
            ],
          ),
        ),
      );

      final style = tester.widget<TextButton>(find.byType(TextButton)).style!;
      expect(style.backgroundColor!.resolve({}), _blue.red);
      expect(
        style.backgroundColor!.resolve({WidgetState.hovered}),
        _blue.redHover,
      );
      expect(style.foregroundColor!.resolve({}), _blue.gold);

      const counter = 'Photos: 3 / 4';
      final badge = tester.widget<Container>(
        find.ancestor(of: find.text(counter), matching: find.byType(Container)),
      );
      final shape = badge.decoration! as ShapeDecoration;
      expect(shape.color, _blue.red);
      expect((shape.shape as RoundedRectangleBorder).side.color, _blue.gold);
      expect(tester.widget<Text>(find.text(counter)).style!.color, _blue.gold);

      final theme = Theme.of(tester.element(find.byType(Scaffold)));
      expect(theme.scaffoldBackgroundColor, _blue.background);
    });

    testWidgets('widgets take the font from the scope', (tester) async {
      final fonty = _blue.withFont('PackFont');
      await tester.pumpWidget(
        app(
          fonty,
          Column(
            children: [
              ThemedButton(label: 'Next', onPressed: () {}),
              const BadgeLabel.counter(taken: 3, total: 4),
              StepSelector(value: 2, onChanged: (_) {}, label: 'Prints'),
            ],
          ),
        ),
      );
      String? family(String text) => tester
          .renderObject<RenderParagraph>(find.text(text))
          .text
          .style
          ?.fontFamily;
      for (final text in ['Next', 'Photos: 3 / 4', 'Prints', '2', '+']) {
        expect(family(text), 'PackFont', reason: text);
      }
    });

    testWidgets('switching palette rebuilds with the new colours', (
      tester,
    ) async {
      Widget start(AppPalette p) =>
          app(p, StartButton(label: 'START', onPressed: () {}));

      Color ribbon() => tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((w) => w.painter)
          .whereType<RibbonPainter>()
          .single
          .fill;

      await tester.pumpWidget(start(AppPalette.christmas));
      expect(ribbon(), AppColors.red);

      await tester.pumpWidget(start(_blue));
      expect(ribbon(), _blue.red);
    });
  });

  group('font', () {
    test('withFont changes every text style and the Material theme', () {
      final p = AppPalette.christmas.withFont('PackFont');
      expect(p.font, 'PackFont');
      expect(p.text.heading.fontFamily, 'PackFont');
      expect(p.text.stepperButton.fontFamily, 'PackFont');
      expect(p.text.onArt(40).fontFamily, 'PackFont');
      expect(p.text.heading.color, p.gold, reason: 'still recoloured');
      expect(p.theme.textTheme.bodyMedium!.fontFamily, 'PackFont');
      expect(p, isNot(AppPalette.christmas), reason: 'scope must notify');
      expect(p.withFont(null), AppPalette.christmas);
    });

    test('systemFontTheme never uses the pack or built-in font', () {
      final p = AppPalette.christmas.withFont('PackFont');
      final family = p.systemFontTheme.textTheme.bodyMedium!.fontFamily;
      expect(family, isNot('PackFont'));
      expect(family, isNot('DynaPuff'));
    });
  });
}
