import 'dart:convert';
import 'dart:io';

import 'package:flutter_photobooth/app.dart';
import 'package:flutter_photobooth/config/theme_pack.dart';
import 'package:flutter_photobooth/screens/admin_screen.dart';
import 'package:flutter_photobooth/screens/title_screen.dart';
import 'package:flutter_photobooth/services/composite_service.dart';
import 'package:flutter_photobooth/services/printer_service.dart';
import 'package:flutter_photobooth/services/session_service.dart';
import 'package:flutter_photobooth/services/settings_service.dart';
import 'package:flutter_photobooth/services/sound_service.dart';
import 'package:flutter_photobooth/theme/app_palette.dart';
import 'package:flutter_photobooth/widgets/pin_pad.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'screens/admin_screen_test.dart' show pumpUntil, typePin;
import 'screens/camera_screen_test.dart' show LogEffect;
import 'support/fake_bundle.dart';
import 'support/fake_camera.dart';

void main() {
  late Directory root;
  late ThemeLibrary themes;
  late SettingsService settings;
  late List<String> soundLog;
  late SoundService sounds;

  setUp(() {
    root = Directory.systemTemp.createTempSync('app_admin_');
    final blue = Directory(p.join(root.path, 'themes', 'blue'))
      ..createSync(recursive: true);
    File(p.join(blue.path, 'theme.json')).writeAsStringSync(
      jsonEncode({
        'name': 'Blue',
        'colours': {'red': '#1E3A8A'},
      }),
    );
    File(p.join(blue.path, 'sounds', 'timer.wav'))
      ..parent.createSync()
      ..writeAsBytesSync([1]);
    themes = ThemeLibrary(
      Directory(p.join(root.path, 'themes')),
      bundle: legacyFrameBundle(),
    );
    settings = SettingsService(
      File(p.join(root.path, 'settings.json')),
      defaultPin: '123456',
    );
    soundLog = [];
  });
  tearDown(() => root.deleteSync(recursive: true));

  Future<void> pumpApp(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1920, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final theme = (await tester.runAsync(themes.loadBuiltIn))!;
    sounds = SoundService(createEffect: () => LogEffect(soundLog));
    await sounds.load();
    await tester.pumpWidget(
      PhotoboothApp(
        camera: FakeCameraService(warmUp: Duration.zero),
        session: SessionService(root: root),
        sounds: sounds,
        catalog: theme.catalog,
        palette: theme.palette,
        art: theme.art,
        composer: CompositeService(bundle: legacyFrameBundle()),
        printer: MockPrinterService(),
        themes: themes,
        settings: settings,
        theme: theme,
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }

  Future<void> holdCorner(WidgetTester tester) async {
    final gesture = await tester.startGesture(const Offset(40, 40));
    await tester.pump(
      TitleScreen.adminHold + const Duration(milliseconds: 100),
    );
    await gesture.up();
    await tester.pumpAndSettle();
  }

  // The app's palette: the outermost scope (the admin screen nests its own,
  // fixed one).
  AppPalette palette(WidgetTester tester) =>
      tester.widget<PaletteScope>(find.byType(PaletteScope).first).palette;

  testWidgets('corner → PIN → admin → switch theme → close', (tester) async {
    await pumpApp(tester);
    await holdCorner(tester);
    expect(find.byType(PinPad), findsOneWidget);

    await typePin(tester, '123456');
    // Not pumpAndSettle: the list's loading bar animates until IO is done.
    await pumpUntil(tester, find.byKey(const Key('theme-blue')));
    await tester.pump(const Duration(milliseconds: 300)); // dialog fades
    expect(find.byType(PinPad), findsNothing);

    await tester.tap(
      find.descendant(
        of: find.byKey(const Key('theme-blue')),
        matching: find.text('Use'),
      ),
    );
    await pumpUntil(tester, find.text('In use: Blue'));
    expect(settings.activeTheme, 'blue');
    expect(palette(tester).red, const Color(0xFF1E3A8A));
    expect(
      AppPalette.of(tester.element(find.byType(Scaffold).first)).red,
      AppPalette.christmas.red,
      reason: 'the admin screen keeps the built-in colours',
    );
    await sounds.playTimer();
    expect(soundLog, ['timer.wav play'], reason: "the pack's bells");

    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.text('START'), findsOneWidget);
    expect(palette(tester).red, const Color(0xFF1E3A8A), reason: 'kept');
  });

  testWidgets('cancelling the PIN stays on the title screen', (tester) async {
    await pumpApp(tester);
    await holdCorner(tester);
    await typePin(tester, '000000');
    await tester.pump();
    expect(find.textContaining('Wrong PIN'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Cancel'));
    await tester.pumpAndSettle();
    expect(find.byType(AdminScreen), findsNothing);
    expect(find.text('START'), findsOneWidget);
  });

  testWidgets('no admin corner without themes/settings', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final sounds = SoundService(createEffect: () => LogEffect([]));
    await sounds.load();
    final theme = (await tester.runAsync(themes.loadBuiltIn))!;
    await tester.pumpWidget(
      PhotoboothApp(
        camera: FakeCameraService(warmUp: Duration.zero),
        session: SessionService(root: root),
        sounds: sounds,
        catalog: theme.catalog,
        composer: CompositeService(),
        printer: MockPrinterService(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const Key('admin-corner')), findsNothing);
  });
}
