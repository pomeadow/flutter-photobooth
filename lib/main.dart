import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'config/theme_pack.dart';
import 'services/composite_service.dart';
import 'services/kiosk_service.dart';
import 'services/session_service.dart';
import 'services/settings_service.dart';
import 'services/sound_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final session = await SessionService.inDocuments();
  // Theme pack (step 26): the one chosen in the admin screen, unless
  // --dart-define=THEME=<folder> overrides it. Missing/bad files fall back
  // to the built-in look.
  final settings = await SettingsService.inDocuments(
    defaultPin: adminPinChoice,
  );
  final themeTimer = Stopwatch()..start();
  final themes = await ThemeLibrary.inDocuments();
  final theme = await themes.load(
    themeChoice.isNotEmpty ? themeChoice : settings.activeTheme,
  );
  debugPrint(
    'Theme: ${theme.name}, ${theme.catalog.templates.length} frames, '
    'loaded in ${themeTimer.elapsedMilliseconds} ms (${themes.root.path})',
  );
  for (final warning in theme.warnings) {
    debugPrint('Theme warning: $warning');
  }
  final sounds = SoundService();
  await sounds.load(bells: theme.bellsSound, shutter: theme.shutterSound);
  final camera = createCamera();
  // --dart-define=GESTURE=off turns hand gestures off (no model, no frames).
  // Null too on Windows (no frame stream) or if the models fail to load.
  final gestures = await createGestureService(camera);

  final kiosk = KioskService();
  const kioskOn = KioskService.enabledByDefault;

  runApp(
    PhotoboothApp(
      camera: camera,
      session: session,
      sounds: sounds,
      catalog: theme.catalog,
      palette: theme.palette,
      art: theme.art,
      composer: CompositeService(),
      // Mock (log only) by default; --dart-define=PRINTER=network sends each
      // sheet to the print server.
      printer: createPrinter(),
      // --dart-define=GIF=off turns the guest GIF off.
      gifs: createGifService(),
      // --dart-define=DRIVE_SERVER=http://host:8766 turns Drive upload + QR on.
      drive: createDriveUploader(),
      gestures: gestures,
      // --dart-define=AUTO_COUNTDOWN=off waits for a palm before each photo.
      autoCountdown: autoCountdownChoice != 'off',
      // Admin screen (step 26): hold the title screen's top-left corner 3 s,
      // then the PIN (--dart-define=ADMIN_PIN, default 000000).
      themes: themes,
      settings: settings,
      theme: theme,
      kiosk: kioskOn ? kiosk : null,
      openFolder: kiosk.canOpenFolders ? kiosk.openFolder : null,
    ),
  );

  // Full screen + screen always on, in release builds (event devices).
  // `flutter run` stays windowed; override with --dart-define=KIOSK=true.
  if (kioskOn) unawaited(kiosk.enter());
}
