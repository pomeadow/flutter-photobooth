import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter_photobooth/services/drive_upload_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'config/photo_filters.dart';
import 'config/templates.dart';
import 'config/theme_pack.dart';
import 'screens/admin_screen.dart';
import 'screens/camera_screen.dart';
import 'screens/filter_screen.dart';
import 'screens/print_screen.dart';
import 'screens/selection_screen.dart';
import 'screens/share_screen.dart';
import 'screens/title_screen.dart';
import 'services/settings_service.dart';
import 'services/camera/camera_service.dart';
import 'services/camera/capture_server.dart';
import 'services/camera/ios_camera_service.dart';
import 'services/camera/macos_camera_service.dart';
import 'services/camera/plugin_camera_service.dart';
import 'services/composite_service.dart';
import 'services/gesture_service.dart';
import 'services/gif_service.dart';
import 'services/guest_gifs.dart';
import 'services/kiosk_service.dart';
import 'services/printer_service.dart';
import 'services/session_service.dart';
import 'services/sound_service.dart';
import 'theme/app_palette.dart';
import 'theme/theme_art.dart';
import 'widgets/button_sound_scope.dart';

/// Which camera to open by name, e.g. `--dart-define=CAMERA_NAME=Logitech`
/// (case-insensitive substring). Unset → the automatic choice in
/// `CameraChoice.pick`: an external camera first, then the built-in one;
/// ignored cameras (see `CameraChoice`) are used only if named here or if
/// nothing else is found. The app logs the camera list and its choice at
/// startup.
const String cameraName = String.fromEnvironment('CAMERA_NAME');

/// The real camera for this platform. There is no fake camera in the app —
/// like py-photobooth; the fake lives in `test/support/` for tests only.
CameraService createCamera() {
  final name = cameraName.isEmpty ? null : cameraName;
  if (Platform.isMacOS) {
    return MacosCameraService(config: CameraConfig(name: name));
  }
  if (Platform.isIOS) {
    // iPad booth: an external (USB-C) camera if attached (iPadOS 17+),
    // else the front camera, which faces the guests.
    return IosCameraService(
      config: CameraConfig(name: name, facing: CameraFacing.front),
    );
  }
  // Windows (+ Android/web via the `camera` plugin). Unsupported platforms
  // report "No camera found" through the camera status.
  return PluginCameraService(config: CameraConfig(name: name));
}

/// The Print button's work: encode [sheet] at 300 DPI, save a new
/// `final_composite_*.png` in the session (every press, as in Python), then
/// send it to [printer] with the guest's [name]. Returns the saved file.
///
/// [printSheet] is the frame's print version (`<name>.print.png`, made with
/// the margins the printer needs); when given, it is what gets printed, while
/// the saved file (and the Drive download) stays [sheet], the version the
/// guest saw on screen.
///
/// [onSaved] gets the saved file and its bytes **before** printing starts, so
/// the upload happens even when the print fails.
Future<File> saveAndPrint({
  required ui.Image sheet,
  required int prints,
  required CompositeService composer,
  required SessionService session,
  required PrinterService printer,
  FutureOr<ui.Image>? printSheet,
  String? name,
  void Function(File file, Uint8List png)? onSaved,
}) async {
  final png = await composer.encodePng(sheet);
  final file = await session.saveFinalComposite(png);
  onSaved?.call(file, png);
  final job = file.uri.pathSegments.last.replaceAll('.png', '');
  final toPrint = printSheet == null
      ? png
      : await composer.encodePng(await printSheet);
  await printer.printSheet(toPrint, prints: prints, jobName: job, name: name);
  return file;
}

/// Theme pack folder name in `<documents>/photobooth_themes/` (step 26), from
/// `--dart-define=THEME=<folder>`. Overrides the theme saved by the admin
/// screen (for development); empty = use the saved one.
const String themeChoice = String.fromEnvironment('THEME');

/// The admin PIN until one is set on the device (6 digits; step 26), from
/// `--dart-define=ADMIN_PIN=…`. Default `000000`: change it on first use.
const String adminPinChoice = String.fromEnvironment(
  'ADMIN_PIN',
  defaultValue: SettingsService.fallbackPin,
);

/// The guest's GIF (made after the camera screen, shown on the share
/// screen). On unless `--dart-define=GIF=off`. With GIF and Drive both off,
/// Print shows Python's "Sent to print" popup instead of the share screen.
const String gifChoice = String.fromEnvironment('GIF', defaultValue: 'on');

/// Null = feature off: no GIF is made, saved, shown or uploaded.
GifService? createGifService() =>
    gifChoice == 'off' ? null : const GifService();

/// The "Pick your look" screen between the camera and the selection screen
/// (step 27). On unless `--dart-define=FILTERS=off`; off = no Look screen,
/// photos and GIF as captured.
const String filterChoice = String.fromEnvironment(
  'FILTERS',
  defaultValue: 'on',
);

/// Hand-gesture capture (step 23): an open palm held ~1 s cuts the countdown
/// to 3 s. The admin's "Hand gestures" switch decides; this
/// (`--dart-define=GESTURE=off`) is only its starting value. While off, no
/// model is loaded and no frame stream is opened.
const String gestureChoice = String.fromEnvironment(
  'GESTURE',
  defaultValue: 'on',
);

/// The automatic countdown. The admin's "Auto countdown" switch decides;
/// this (`--dart-define=AUTO_COUNTDOWN=off`) is only its starting value. Off:
/// each photo starts with an open palm or the Capture button.
const String autoCountdownChoice = String.fromEnvironment(
  'AUTO_COUNTDOWN',
  defaultValue: 'on',
);

/// The hand-gesture service, or null when gestures are off ([choice]), the
/// camera can't stream frames (Windows), or the models fail to load. Never
/// throws, so a gesture problem never blocks launch.
Future<GestureService?> createGestureService(
  CameraService camera, {
  String choice = gestureChoice,
  Future<GestureService> Function()? load,
}) async {
  if (choice == 'off') return null;
  if (!camera.supportsFrames) {
    debugPrint('Gestures: this camera has no frame stream; gestures off');
    return null;
  }
  try {
    return await (load ?? HandDetectionGestureService.load)();
  } catch (error) {
    debugPrint('Gestures: models could not be loaded; gestures off: $error');
    return null;
  }
}

/// Upload to Drive + QR code on the share screen. Defaults of the admin's
/// Connections card (off unless a server is set):
/// `--dart-define=DRIVE_SERVER=http://host:8766`
/// `--dart-define=DRIVE_API_KEY=...` (if the server sets API_KEY)
const String driveServer = String.fromEnvironment('DRIVE_SERVER');
const String driveApiKey = String.fromEnvironment('DRIVE_API_KEY');

/// The Drive uploader for [server] (sent [apiKey] as `X-Api-Key` unless
/// empty).
DriveUploadService createDriveUploader(String server, String apiKey) =>
    NetworkDriveUploadService(
      server: Uri.parse(server),
      apiKey: apiKey.isEmpty ? null : apiKey,
    );

/// Which printer. Printing itself lives in the user's separate printer code
/// (python_parallel_print behind a small print server); this app only sends
/// it the sheet. These build settings are the defaults of the admin's
/// Connections card, which decides once set:
/// - `--dart-define=PRINTER=mock` (default): log only, and save each sheet it
///   receives as `mock_print_<time>.png` in the folder from [mockFolder]
///   (the current session's).
/// - `--dart-define=PRINTER=network --dart-define=PRINT_SERVER=http://host:8765`:
///   send each sheet to the print server (default server: localhost:8765).
const String printerChoice = String.fromEnvironment(
  'PRINTER',
  defaultValue: 'mock',
);
const String printServer = String.fromEnvironment(
  'PRINT_SERVER',
  defaultValue: 'http://localhost:8765',
);

PrinterMode get printerModeChoice =>
    printerChoice == 'network' ? PrinterMode.network : PrinterMode.mock;

PrinterService createPrinter(
  PrinterMode mode,
  String server, {
  Directory? Function()? mockFolder,
}) => mode == PrinterMode.network
    ? NetworkPrinterService(server: Uri.parse(server))
    : MockPrinterService(saveInto: mockFolder);

/// Photos from the camera server (py-capture-server: the real camera,
/// tethered to a Mac), with the preview frame as fallback. Defaults of the
/// admin's Connections card:
/// `--dart-define=CAPTURE=on --dart-define=CAPTURE_SERVER=http://host:8767`.
const String captureChoice = String.fromEnvironment(
  'CAPTURE',
  defaultValue: 'off',
);
const String captureServer = String.fromEnvironment(
  'CAPTURE_SERVER',
  defaultValue: 'http://photobooth-mac.local:8767',
);

enum _Screen { title, camera, look, selection, print, share, admin }

/// App shell: owns the services and switches screens.
///
/// Port of py-photobooth `ui/main_window.py` (QStackedWidget +
/// `navigate_to_screen`). The camera starts at launch and stays on, like
/// Python; going back to the title resets the session.
class PhotoboothApp extends StatefulWidget {
  const PhotoboothApp({
    super.key,
    required this.camera,
    required this.session,
    required this.sounds,
    required this.catalog,
    required this.composer,
    required this.printer,
    this.gifs = const GifService(),
    this.drive,
    this.gestures,
    this.loadGestures,
    this.autoCountdown = true,
    this.filters = false,
    this.palette = AppPalette.christmas,
    this.art = ThemeArt.builtIn,
    this.themes,
    this.settings,
    this.theme,
    this.kiosk,
    this.openFolder,
    this.makePrinter,
    this.makeDrive,
  });

  final CameraService camera;
  final SessionService session;
  final SoundService sounds;
  final TemplateCatalog catalog;

  /// Colours for every screen (step 26: from the active theme pack).
  final AppPalette palette;

  /// Title background and button artwork (step 26: from the active pack).
  final ThemeArt art;

  /// Theme packs, settings and the theme in use ([catalog], [palette] and
  /// [art] come from it). All three are needed for the admin screen (held
  /// title-screen corner + PIN); without them there is no admin corner.
  final ThemeLibrary? themes;
  final SettingsService? settings;
  final LoadedTheme? theme;

  /// Kiosk mode, when on: the hidden pointer is shown while admin is open.
  final KioskService? kiosk;

  /// "Open themes folder" in the admin screen (null hides it).
  final Future<void> Function(Directory folder)? openFolder;

  /// Shared, so photo decodes cached while previewing are reused when
  /// printing.
  final CompositeService composer;

  /// Where sheets go: the print server (`PRINTER=network`) or the mock that
  /// only logs (default). See [createPrinter].
  final PrinterService printer;

  /// With [settings]: makes the printer the admin's Connections card chose
  /// (see [createPrinter]); [printer] is then unused. Null = always
  /// [printer].
  final PrinterService Function(PrinterMode mode, String server)? makePrinter;

  /// Makes the guest's GIF from all 4 photos after the camera screen.
  /// Null = feature off (`--dart-define=GIF=off`).
  final GifService? gifs;

  // Null = feature off: nothing is uploaded and no QR is shown.
  final DriveUploadService? drive;

  /// With [settings]: makes the Drive uploader the admin's Connections card
  /// set up (see [createDriveUploader]); [drive] is then unused.
  final DriveUploadService Function(String server, String apiKey)? makeDrive;

  /// Open-palm detection on the camera screen, if already loaded. Null = not
  /// loaded (off at start-up, or unsupported).
  final GestureService? gestures;

  /// Loads the hand model when the admin switches gestures on and it isn't
  /// loaded yet ([createGestureService]); null = it can't be loaded here.
  final Future<GestureService?> Function()? loadGestures;

  /// False = the camera screen waits for a palm or Capture before each
  /// photo. With [settings], the admin's "Auto countdown" switch decides.
  final bool autoCountdown;

  /// Show the "Pick your look" screen after the camera (step 27,
  /// `FILTERS`). Off = straight to selection, photos as captured.
  /// With [settings], the admin's switch decides instead.
  final bool filters;

  @override
  State<PhotoboothApp> createState() => _PhotoboothAppState();
}

class _PhotoboothAppState extends State<PhotoboothApp> {
  _Screen _screen = _Screen.title;

  /// The look in use; the admin screen can switch it (step 26).
  late TemplateCatalog _catalog = widget.catalog;
  late AppPalette _palette = widget.palette;
  late ThemeArt _art = widget.art;

  /// The hand-gesture service; loaded later if the admin switches it on.
  late GestureService? _gestures = widget.gestures;
  late LoadedTheme? _theme = widget.theme;

  /// For dialogs opened by the shell (the admin PIN), below MaterialApp.
  final _navigator = GlobalKey<NavigatorState>();
  bool _askingPin = false;
  bool _starting = false;
  List<String> _photos = const [];
  Selection? _selection;

  /// The guest's name from the print screen (sent to the print server).
  String _guestName = '';

  /// The guest's colour look (step 27); Original when the Look screen is off.
  PhotoFilter _look = PhotoFilter.original;

  /// This guest's GIF, encoded per look and saved on Print (null = GIF off).
  GuestGifs? _guestGifs;

  /// The GIF shown on the share screen: the printed look's, set on Print.
  Future<Uint8List?>? _gif;

  /// This guest's Drive folder (for the QR code), started when the camera
  /// finishes (null = Drive off).
  Future<DriveFolder?>? _driveFolder;

  /// Whether the last Print was sent (shown on the share screen).
  bool _printed = true;

  /// Palm events for the current camera-screen visit (null = no gestures).
  /// Made once per visit; listening starts the camera's frame stream and
  /// leaving the screen stops it.
  PalmWatch? _palms;

  /// The camera server for this guest's photos (null = the camera's own),
  /// from the admin's Connections card when START is pressed.
  CaptureServer? _captureServer;

  /// The printer from the admin's Connections card, kept while its mode and
  /// address stay the same.
  ({PrinterMode mode, String server, PrinterService printer})? _madePrinter;

  /// The Drive uploader from the Connections card, kept while unchanged.
  ({String server, String key, DriveUploadService drive})? _madeDrive;

  /// Null = Drive off: nothing is uploaded and no QR is shown.
  DriveUploadService? get _drive {
    final settings = widget.settings;
    final make = widget.makeDrive;
    if (settings == null || make == null) return widget.drive;
    if (!settings.driveOn) return null;
    final server = settings.driveServer;
    final key = settings.driveApiKey;
    final made = _madeDrive;
    if (made != null && made.server == server && made.key == key) {
      return made.drive;
    }
    final drive = make(server, key);
    _madeDrive = (server: server, key: key, drive: drive);
    return drive;
  }

  PrinterService get _printer {
    final settings = widget.settings;
    final make = widget.makePrinter;
    if (settings == null || make == null) return widget.printer;
    final mode = settings.printerMode;
    final server = settings.printServer;
    final made = _madePrinter;
    if (made != null && made.mode == mode && made.server == server) {
      return made.printer;
    }
    final printer = make(mode, server);
    _madePrinter = (mode: mode, server: server, printer: printer);
    return printer;
  }

  @override
  void initState() {
    super.initState();
    unawaited(widget.camera.start());
  }

  @override
  void dispose() {
    unawaited(widget.camera.stop());
    widget.camera.dispose();
    unawaited(widget.sounds.dispose());
    unawaited(_gestures?.dispose());
    super.dispose();
  }

  Future<void> _start() async {
    setState(() => _starting = true);
    try {
      await widget.session.createSession();
      if (mounted) {
        setState(() {
          final camera = widget.camera;
          _palms = camera.supportsFrames && _gesturesOn
              ? _gestures?.palms(camera.frames())
              : null;
          final settings = widget.settings;
          _captureServer = settings != null && settings.captureOn
              ? CaptureServer(server: Uri.parse(settings.captureServer))
              : null;
          _screen = _Screen.camera;
        });
      }
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  bool get _adminAvailable =>
      widget.themes != null && widget.settings != null && _theme != null;

  /// Title corner held: PIN, then the admin screen.
  Future<void> _openAdmin() async {
    final context = _navigator.currentContext;
    if (_askingPin || _screen != _Screen.title || context == null) return;
    _askingPin = true;
    try {
      await widget.kiosk?.setPointerVisible(true);
      if (!context.mounted) return;
      final ok = await askAdminPin(context, widget.settings!);
      if (!mounted) return;
      if (ok) {
        setState(() => _screen = _Screen.admin);
      } else {
        await widget.kiosk?.setPointerVisible(false);
      }
    } finally {
      _askingPin = false;
    }
  }

  void _closeAdmin() {
    unawaited(widget.kiosk?.setPointerVisible(false));
    setState(() => _screen = _Screen.title);
  }

  /// Puts [theme] into use: colours, art, frames now; sounds reloaded.
  Future<void> _applyTheme(LoadedTheme theme) async {
    await widget.sounds.load(
      timer: theme.timerSound,
      shutter: theme.shutterSound,
      buttons: theme.buttonSounds,
    );
    widget.composer.clearCache();
    if (!mounted) return;
    setState(() {
      _theme = theme;
      _catalog = theme.catalog;
      _palette = theme.palette;
      _art = theme.art;
    });
    debugPrint('Theme: switched to ${theme.name}');
    for (final warning in theme.warnings) {
      debugPrint('Theme warning: $warning');
    }
  }

  void _toTitle() {
    widget.session.reset();
    widget.composer.clearCache();
    setState(() {
      _photos = const [];
      _selection = null;
      _look = PhotoFilter.original;
      _guestName = '';
      _guestGifs = null;
      _gif = null;
      _driveFolder = null;
      _palms = null;
      _screen = _Screen.title;
    });
  }

  /// The camera is done: the Look screen (when on), else selection.
  Future<void> _afterCamera() async {
    final files = await widget.session.listPhotos();
    if (!mounted) return;
    final photos = [for (final f in files) f.path];
    final session = widget.session.current;
    final gifs = widget.gifs;
    setState(() {
      _photos = photos;
      // All the photos → GIF, made per look in the background.
      _guestGifs = gifs == null
          ? null
          : GuestGifs(
              gifs: gifs,
              photos: photos,
              session: session,
              sessions: widget.session,
              drive: _drive,
            );
      _driveFolder = _shareFolder(session);
      _palms = null;
    });
    if (_filtersOn) {
      setState(() => _screen = _Screen.look);
    } else {
      _chooseLook(PhotoFilter.original);
    }
  }

  /// The admin's switch, read per guest (so a change applies to the next
  /// guest); the build setting without settings.
  bool get _filtersOn => widget.settings?.filtersEnabled ?? widget.filters;

  /// Whether guests get hand gestures (the admin's switch; without settings,
  /// whenever a service was given).
  bool get _gesturesOn => widget.settings?.gesturesEnabled ?? true;

  /// For the admin's "Hand gestures" switch: makes sure the model is loaded.
  /// False if it can't be (the camera has no frame stream, or it failed).
  Future<bool> _ensureGestures() async {
    if (_gestures != null) return true;
    final load = widget.loadGestures;
    if (load == null) return false;
    _gestures = await load();
    return _gestures != null;
  }

  /// Look chosen: start its GIF now (ready by the share screen), then
  /// selection.
  void _chooseLook(PhotoFilter look) {
    unawaited(_guestGifs?.encode(look));
    setState(() {
      _look = look;
      _screen = _Screen.selection;
    });
  }

  /// Every photo through the guest's look.
  Map<String, PhotoFilter> _lookFor(List<String> photos) =>
      _look == PhotoFilter.original
      ? const {}
      : {for (final photo in photos) photo: _look};

  /// Folder link for the QR (null = off or failed; never throws).
  Future<DriveFolder?>? _shareFolder(Session? session) {
    final drive = _drive;
    if (drive == null || session == null) return null;
    final name = p.basename(session.folder.path); // session_YYYYmmdd_HHMMSS
    return drive
        .folder(name)
        .then<DriveFolder?>(
          (f) => f,
          onError: (Object e) {
            debugPrint('Drive folder failed: $e');
            return null;
          },
        );
  }

  Future<void> _printSheet(ui.Image sheet, int prints, String name) async {
    // The look is final now: save + upload its GIF (once), even if the
    // print fails (a failed print still goes to the share screen).
    final guestGifs = _guestGifs;
    if (guestGifs != null && !guestGifs.isCommitted) {
      unawaited(guestGifs.commit(_look));
      _gif = guestGifs.encode(_look);
    }
    final session = widget.session.current;
    // A frame with a print version (`<name>.print.png`) prints that design;
    // the sheet shown (and saved) is the screen one.
    final selection = _selection!;
    final printVersion = selection.template.printVersion;
    final printSheet = printVersion == null
        ? null
        : widget.composer.compose(
            printVersion,
            selection.photos,
            filters: _lookFor(selection.photos),
          );
    // Awaited in saveAndPrint, after the save: if it fails, the guest's sheet
    // is still saved and uploaded.
    printSheet?.ignore();
    try {
      await saveAndPrint(
        sheet: sheet,
        printSheet: printSheet,
        prints: prints,
        composer: widget.composer,
        session: widget.session,
        printer: _printer,
        name: name,
        onSaved: (file, png) => _uploadSheet(file, png, session),
      );
    } finally {
      printSheet?.then((image) => image.dispose()).ignore();
    }
  }

  /// Uploads a saved sheet in the background, whatever the printer does.
  /// Failures are only logged.
  void _uploadSheet(File file, Uint8List png, Session? session) {
    final drive = _drive;
    if (drive == null || session == null) return;
    unawaited(
      drive
          .upload(
            png,
            name: p.basename(file.path),
            session: p.basename(session.folder.path),
            contentType: 'image/png',
          )
          .then<void>(
            (_) {},
            onError: (Object e) => debugPrint('Upload failed: $e'),
          ),
    );
  }

  Future<ui.Image> _buildPreview(FrameTemplate t, List<String> photos) async {
    final clock = Stopwatch()..start();
    final composite = await widget.composer.compose(
      t,
      photos,
      filters: _lookFor(photos),
    );
    // Frames whose two strips differ show the whole sheet.
    if (t.layout.previewFull) {
      _logPreview(t, clock);
      return composite;
    }
    try {
      return await widget.composer.previewStrip(composite);
    } finally {
      composite.dispose();
      _logPreview(t, clock);
    }
  }

  /// Debug-only: how long a selection-screen preview took, start to finish
  /// (the `Compose` line before it has the split).
  void _logPreview(FrameTemplate t, Stopwatch clock) {
    if (!kDebugMode) return;
    debugPrint(
      'Preview: ${t.name} · ${_look.id} · ${clock.elapsedMilliseconds} ms',
    );
  }

  void _playButton(ButtonSound sound) =>
      unawaited(widget.sounds.playButton(sound));

  @override
  Widget build(BuildContext context) {
    return PaletteScope(
      palette: _palette,
      child: ThemeArtScope(
        art: _art,
        child: ButtonSoundScope(onPlay: _playButton, child: _app()),
      ),
    );
  }

  Widget _app() {
    return MaterialApp(
      title: 'Flutter Photobooth',
      debugShowCheckedModeBanner: false,
      theme: _palette.theme,
      navigatorKey: _navigator,
      home: switch (_screen) {
        _Screen.title => TitleScreen(
          onStart: _starting ? null : _start,
          onAdmin: _adminAvailable ? _openAdmin : null,
        ),
        _Screen.admin => AdminScreen(
          library: widget.themes!,
          settings: widget.settings!,
          theme: _theme!,
          onApply: _applyTheme,
          onClose: _closeAdmin,
          onOpenFolder: widget.openFolder,
          gesturesAvailable: widget.camera.supportsFrames,
          loadGestures: _ensureGestures,
        ),
        _Screen.camera => CameraScreen(
          camera: widget.camera,
          sounds: widget.sounds,
          onPhoto: (photo) =>
              widget.session.savePhoto(photo.bytes, extension: photo.extension),
          onBack: _toTitle,
          onDone: _afterCamera,
          palms: _palms,
          autoStart: widget.settings?.autoCountdown ?? widget.autoCountdown,
          takePhoto: _captureServer == null
              ? null
              : () => captureWithFallback(_captureServer!, widget.camera),
          flashFirst: _captureServer != null,
        ),
        _Screen.look => FilterScreen(
          photoPaths: _photos,
          initial: _look,
          onNext: _chooseLook,
          onStartOver: _toTitle,
        ),
        _Screen.selection => SelectionScreen(
          photoPaths: _photos,
          initialSelection: _selection,
          catalog: _catalog,
          buildPreview: _buildPreview,
          look: _look,
          onNext: (selection) => setState(() {
            _selection = selection;
            _screen = _Screen.print;
          }),
          onStartOver: _toTitle,
          onBack: _filtersOn
              ? (picks) => setState(() {
                  _selection = picks;
                  _screen = _Screen.look;
                })
              : null,
        ),
        _Screen.print => PrintScreen(
          buildSheet: () => widget.composer.compose(
            _selection!.template,
            _selection!.photos,
            filters: _lookFor(_selection!.photos),
          ),
          printSheet: _printSheet,
          initialName: _guestName,
          onNameChanged: (name) => _guestName = name,
          previewFull: _selection!.template.layout.previewFull,
          onBack: () => setState(() => _screen = _Screen.selection),
          onStartOver: _toTitle,
          // Nothing to share (GIF and Drive both off) → the print popup.
          onPrinted: _guestGifs == null && _driveFolder == null
              ? null
              : (printed) => setState(() {
                  _printed = printed;
                  _screen = _Screen.share;
                }),
        ),
        _Screen.share => ShareScreen(
          printed: _printed,
          gif: _gif,
          driveFolder: _driveFolder,
          onDone: _toTitle,
        ),
      },
    );
  }
}
