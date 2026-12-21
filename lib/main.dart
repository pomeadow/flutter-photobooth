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
    // The admin's switches start as these build settings (all default on).
    defaultFilters: filterChoice != 'off',
    defaultGestures: gestureChoice != 'off',
    defaultAutoCountdown: autoCountdownChoice != 'off',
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
  await sounds.load(
    timer: theme.timerSound,
    shutter: theme.shutterSound,
    buttons: theme.buttonSounds,
  );
  final camera = createCamera();
  // The hand model loads only while the admin's "Hand gestures" is on
  // (starts as --dart-define=GESTURE); switching it on later loads it then.
  // Null too on Windows (no frame stream) or if the models fail to load.
  final gestures = settings.gesturesEnabled
      ? await createGestureService(camera, choice: 'on')
      : null;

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
      printer: createPrinter(mockFolder: () => session.current?.folder),
      // --dart-define=GIF=off turns the guest GIF off.
      gifs: createGifService(),
      // --dart-define=FILTERS=off skips the "Pick your look" screen.
      filters: filterChoice != 'off',
      // --dart-define=DRIVE_SERVER=http://host:8766 turns Drive upload + QR on.
      drive: createDriveUploader(),
      gestures: gestures,
      loadGestures: () => createGestureService(camera, choice: 'on'),
      // The admin's "Auto countdown" decides (starts as AUTO_COUNTDOWN).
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
