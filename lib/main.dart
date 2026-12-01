import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'config/templates.dart';
import 'services/composite_service.dart';
import 'services/kiosk_service.dart';
import 'services/session_service.dart';
import 'services/sound_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final session = await SessionService.inDocuments();
  final sounds = SoundService();
  await sounds.load();
  final catalog = await TemplateCatalog.load();
  final camera = createCamera();
  // --dart-define=GESTURE=off turns hand gestures off (no model, no frames).
  // Null too on Windows (no frame stream) or if the models fail to load.
  final gestures = await createGestureService(camera);

  runApp(
    PhotoboothApp(
      camera: camera,
      session: session,
      sounds: sounds,
      catalog: catalog,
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
    ),
  );

  // Full screen + screen always on, in release builds (event devices).
  // `flutter run` stays windowed; override with --dart-define=KIOSK=true.
  if (KioskService.enabledByDefault) unawaited(KioskService().enter());
}
