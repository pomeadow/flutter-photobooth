import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/rendering.dart';
import 'package:flutter_photobooth/config/theme_pack.dart';
import 'package:flutter_photobooth/screens/admin_screen.dart';
import 'package:flutter_photobooth/services/settings_service.dart';
import 'package:flutter_photobooth/services/sound_service.dart';
import 'package:flutter_photobooth/theme/app_palette.dart';
import 'package:flutter_photobooth/theme/theme_art.dart';
import 'package:flutter_photobooth/widgets/pin_pad.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../config/templates_test.dart' show sidecar, stripSlots;
import '../support/fake_bundle.dart';

/// Lets real file IO finish: pumps with real time until [finder] matches.
Future<void> pumpUntil(
  WidgetTester tester,
  Finder finder, {
  int tries = 100,
}) async {
  for (var i = 0; i < tries; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
    if (finder.evaluate().isNotEmpty) return;
  }
  throw TestFailure('Timed out waiting for $finder');
}

Future<void> typePin(WidgetTester tester, String pin) async {
  for (final d in pin.split('')) {
    await tester.tap(find.bySemanticsLabel(d).last);
    await tester.pump();
  }
}

final _pixel = Uint8List.fromList(
  base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
  ),
);

void main() {
  late Directory root;
  late Directory wedding;
  late ThemeLibrary library;
  late SettingsService settings;
  late List<LoadedTheme> applied;
  late List<Uint8List> detected;

  setUp(() {
    root = Directory.systemTemp.createTempSync('admin_');
    wedding = Directory(p.join(root.path, 'wedding'))..createSync();
    File(p.join(wedding.path, 'theme.json'))
        .writeAsStringSync(jsonEncode({'name': 'Wedding'}));
    final frames = Directory(p.join(wedding.path, 'frames'))..createSync();
    File(p.join(frames.path, 'a.png')).writeAsBytesSync(frameImage(1200, 1800));
    File(p.join(frames.path, 'a.json')).writeAsStringSync(sidecar());
    File(p.join(frames.path, 'b.png')).writeAsBytesSync(frameImage(1200, 1800));
    library = ThemeLibrary(root, bundle: legacyFrameBundle());
    settings = SettingsService(
      File(p.join(root.path, 'settings.json')),
      defaultPin: '123456',
    );
    applied = [];
    detected = [];
  });
  tearDown(() => root.deleteSync(recursive: true));

  Future<void> pumpAdmin(WidgetTester tester, {String? themeId}) async {
    tester.view.physicalSize = const Size(1400, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final theme = (await tester.runAsync(() => library.load(themeId)))!;
    await tester.pumpWidget(
      MaterialApp(
        home: AdminScreen(
          library: library,
          settings: settings,
          theme: theme,
          onApply: (t) async => applied.add(t),
          onClose: () {},
          imageFor: (_) => MemoryImage(_pixel),
          detect: (bytes) async {
            detected.add(bytes);
            return (
              width: 1200,
              height: 1800,
              photos: 4,
              slots: [for (final s in stripSlots) s],
            );
          },
        ),
      ),
    );
    await pumpUntil(tester, find.byKey(const Key('theme-wedding')));
  }

  testWidgets('lists the built-in look and the packs', (tester) async {
    await pumpAdmin(tester);
    expect(find.text('In use: Christmas (built-in)'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('theme-built-in')),
        matching: find.text('In use'),
      ),
      findsOneWidget,
    );
    expect(find.text('Wedding'), findsOneWidget);
    expect(find.text('Folder: wedding'), findsOneWidget);
    expect(find.textContaining('Still the built-in PIN'), findsOneWidget);
    expect(find.text('Frames'), findsNothing, reason: 'built-in has none');
  });

  testWidgets('Use switches theme, saves it and applies it', (tester) async {
    await pumpAdmin(tester);
    await tester.tap(
      find.descendant(
        of: find.byKey(const Key('theme-wedding')),
        matching: find.text('Use'),
      ),
    );
    await pumpUntil(tester, find.text('In use: Wedding'));
    await pumpUntil(tester, find.byKey(const Key('frame-b')));

    expect(applied.single.id, 'wedding');
    expect(settings.activeTheme, 'wedding');
    expect(find.byKey(const Key('frame-a')), findsOneWidget);
    expect(find.text('Photo windows not set yet'), findsOneWidget);
  });

  testWidgets('a frame without JSON: find windows, save, offered', (
    tester,
  ) async {
    await pumpAdmin(tester, themeId: 'wedding');
    await pumpUntil(tester, find.byKey(const Key('find-slots-b')));
    await tester.tap(find.byKey(const Key('find-slots-b')));
    await pumpUntil(tester, find.text('Save slots'));
    expect(detected, hasLength(1));
    expect(find.byKey(const Key('slot-photos')), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const Key('slot-photos'))).data, '4');
    expect(find.byType(CustomPaint), findsWidgets);

    await tester.tap(find.text('Save slots'));
    await pumpUntil(tester, find.byKey(const Key('frame-on-b')));

    final json = File(p.join(wedding.path, 'frames', 'b.json'));
    expect(json.existsSync(), isTrue);
    expect(jsonDecode(json.readAsStringSync())['photos'], 4);
    expect(applied.last.catalog.templates.map((t) => t.name), ['a', 'b']);
  });

  testWidgets('switching a frame off saves it and reloads', (tester) async {
    await pumpAdmin(tester, themeId: 'wedding');
    await pumpUntil(tester, find.byKey(const Key('frame-on-a')));
    await tester.tap(find.byKey(const Key('frame-on-a')));
    await pumpUntil(tester, find.text('Switched off'));

    expect(
      await tester.runAsync(() => library.frameOptions('wedding')),
      FrameOptions.none.withFrame('a', on: false),
    );
    // a was the only usable frame → built-in frames, with a warning.
    expect(applied.last.catalog.templates.length, 2);
    expect(find.textContaining('switched off'), findsWidgets);
  });

  testWidgets('bleed +1 is saved', (tester) async {
    await pumpAdmin(tester, themeId: 'wedding');
    await pumpUntil(tester, find.byKey(const Key('bleed-a')));
    await tester.tap(find.byTooltip('More bleed'));
    await pumpUntil(tester, find.text('1 px'));
    expect(applied.last.catalog.templates.single.slots.first.x, 39);
  });

  testWidgets('Reload forgets cached images (files replaced by name)', (
    tester,
  ) async {
    await pumpAdmin(tester, themeId: 'wedding');
    final cache = PaintingBinding.instance.imageCache;
    // Its own bytes: a different cache key from the screen's thumbnails.
    final old = MemoryImage(Uint8List.fromList(_pixel));
    await tester.runAsync(
      () => precacheImage(old, tester.element(find.byType(AdminScreen))),
    );
    expect(cache.containsKey(old), isTrue);

    await tester.tap(find.text('Reload'));
    await pumpUntil(tester, find.text('In use: Wedding'));
    await pumpUntil(tester, find.byKey(const Key('frame-a')));
    expect(cache.containsKey(old), isFalse);
  });

  testWidgets('the admin screen uses the system font, not the pack font', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final theme = (await tester.runAsync(() => library.load(null)))!;
    final palette = AppPalette.christmas.withFont('PackFont');
    await tester.pumpWidget(
      PaletteScope(
        palette: palette,
        child: MaterialApp(
          theme: palette.theme,
          home: AdminScreen(
            library: library,
            settings: settings,
            theme: theme,
            onApply: (_) async {},
            onClose: () {},
            imageFor: (_) => MemoryImage(_pixel),
            detect: (_) async => null,
          ),
        ),
      ),
    );
    await pumpUntil(tester, find.byKey(const Key('theme-wedding')));
    await tester.tap(find.text('New theme from built-in'));
    await tester.pumpAndSettle();
    for (final text in [
      'Admin',
      'Wedding',
      'Change PIN',
      'Theme', // section title (Theme.of from the screen's own context)
      'Create', // a dialog's button
    ]) {
      final style = tester
          .renderObject<RenderParagraph>(find.text(text))
          .text
          .style;
      expect(
        style?.fontFamily,
        isNot(anyOf('PackFont', 'DynaPuff')),
        reason: text,
      );
    }
  });

  testWidgets('Change PIN asks twice and saves', (tester) async {
    await pumpAdmin(tester);
    await tester.tap(find.text('Change PIN'));
    await tester.pumpAndSettle();
    await typePin(tester, '246810');
    await tester.pumpAndSettle();
    expect(find.text('Type the new PIN again'), findsOneWidget);
    await typePin(tester, '111111');
    await tester.pump();
    expect(find.textContaining("doesn't match"), findsOneWidget);
    await typePin(tester, '246810');
    // Not pumpAndSettle: the busy bar animates until the file is written.
    await pumpUntil(tester, find.text('PIN changed.'));

    expect(settings.usingDefaultPin, isFalse);
    expect(settings.checkPin('246810'), isA<PinAccepted>());
  });

  testWidgets('askAdminPin: wrong tries, then right', (tester) async {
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
    final ok = askAdminPin(context, settings);
    await tester.pumpAndSettle();
    await typePin(tester, '000000');
    await tester.pump();
    expect(find.text('Wrong PIN — 4 tries left'), findsOneWidget);
    await typePin(tester, '123456');
    await tester.pumpAndSettle();
    expect(await ok, isTrue);
    expect(find.byType(PinPad), findsNothing);
  });

  testWidgets('New theme from built-in: name dialog → new pack listed', (
    tester,
  ) async {
    final bundle = FakeBundle({
      ...legacyFrameBundle().files,
      for (final v in ThemeArt.builtIn.titleBackground.variants)
        v.asset!: frameImage(16, 9),
      ThemeArt.startAsset: frameImage(1600, 796),
      ThemeArt.timerAsset: frameImage(474, 720),
      ThemeArt.counterAsset: frameImage(1089, 839),
      ThemeArt.stepperAsset: frameImage(252, 300),
      SoundService.bellsAsset: [1],
      SoundService.shutterAsset: [2],
    });
    library = ThemeLibrary(root, bundle: bundle);
    await pumpAdmin(tester);

    await tester.tap(find.text('New theme from built-in'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Spring Fair');
    await tester.tap(find.text('Create'));
    // Frames during the dialog's closing animation must not throw.
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 30));
    }
    await pumpUntil(tester, find.byKey(const Key('theme-spring-fair')));
    expect(find.text('Spring Fair'), findsOneWidget);
    expect(
      Directory(p.join(root.path, 'spring-fair', 'frames')).existsSync(),
      isTrue,
    );
  });
}
