import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../services/sound_service.dart';
import '../theme/app_palette.dart';
import '../theme/theme_art.dart';
import '../widgets/design_canvas.dart';
import '../widgets/icon_motion.dart';
import 'find_file.dart';
import 'slot_finder.dart';
import 'templates.dart';

/// Theme packs (step 26): one folder per event look, under [root]
/// (`<app documents>/photobooth_themes/<pack>/`). Every file is optional:
///
/// ```
/// theme.json          {"name": "...", "startLabel": "START", "colours": {"red": "#A12F35", "gold": ..., "background": ...}}
/// background.png      title background (any size; .jpg too); background_4x3.png optional
/// background_screens.png   behind the camera, look, template, print and share screens (+ _4x3)
/// instructions.png    "how it works" picture above START (any size; .jpg too)
/// frames/             frame images + JSON (same rules as assets/templates/)
///                     plus optional Name.print.png print versions
/// buttons/            start.png (any size; replaces the START ribbon),
///                     timer.png 474×720, counter.png 1089×839,
///                     stepper.png 252×300, forward.png and back.png 480×160,
///                     forward_icon.png, back_icon.png (any size)
/// sounds/             timer.*, shutter.* (.wav, .mp3 or .m4a); optional
///                     forward.*, back.*, stepper.* button sounds
/// font.ttf            guest-screen font (.otf too); the admin screen keeps
///                     the system font and the PIN pad the built-in one
/// ```
///
/// Anything missing or bad falls back to the built-in look; problems are
/// collected in [LoadedTheme.warnings] instead of stopping the app.
class ThemeLibrary {
  ThemeLibrary(this.root, {AssetBundle? bundle, FontRegistrar? loadFont})
    : _bundle = bundle ?? rootBundle,
      _loadFont = loadFont ?? _registerFont;

  /// `<app documents>/photobooth_themes/`, created if missing.
  static Future<ThemeLibrary> inDocuments() async {
    final docs = await getApplicationDocumentsDirectory();
    final root = Directory(p.join(docs.path, folderName));
    await root.create(recursive: true);
    return ThemeLibrary(root);
  }

  static const folderName = 'photobooth_themes';

  final Directory root;
  final AssetBundle _bundle;
  final FontRegistrar _loadFont;

  /// The packs in [root], by folder name. Quick: reads only `theme.json`.
  Future<List<ThemePackInfo>> list() async {
    if (!await root.exists()) return [];
    final dirs = [
      await for (final e in root.list(followLinks: false))
        if (e is Directory && !p.basename(e.path).startsWith('.')) e,
    ]..sort((a, b) => a.path.compareTo(b.path));
    return [
      for (final dir in dirs)
        ThemePackInfo(
          id: p.basename(dir.path),
          name: (await _readJson(dir, []))?.name ?? p.basename(dir.path),
          directory: dir,
        ),
    ];
  }

  /// The built-in look: bundled frames, [AppPalette.christmas],
  /// [ThemeArt.builtIn], bundled sounds.
  Future<LoadedTheme> loadBuiltIn() async => LoadedTheme(
    id: null,
    name: LoadedTheme.builtInName,
    palette: AppPalette.christmas,
    art: ThemeArt.builtIn,
    catalog: await TemplateCatalog.load(_bundle),
    timerSound: SoundService.timerAsset,
    shutterSound: SoundService.shutterAsset,
    warnings: const [],
  );

  /// Loads pack [id] (a folder name in [root]), or the built-in look when
  /// [id] is null or empty. A missing pack gives the built-in look with a
  /// warning, so a renamed folder never stops the app.
  Future<LoadedTheme> load(String? id) async {
    if (id == null || id.isEmpty) return loadBuiltIn();
    final dir = Directory(p.join(root.path, id));
    if (id.contains(RegExp(r'[/\\]')) || !await dir.exists()) {
      final builtIn = await loadBuiltIn();
      return builtIn.withWarnings([
        'Theme "$id" was not found in ${root.path}; using the built-in look.',
      ]);
    }

    final warnings = <String>[];
    final json = await _readJson(dir, warnings);
    final art = ThemeArt(
      titleBackground: await _background(dir, 'background', warnings),
      screensBackground: await _background(
        dir,
        'background_screens',
        warnings,
        showWhole: true,
      ),
      start: await _picture(dir, 'buttons', 'start', warnings),
      startLabel: json?.startLabel ?? ThemeArt.builtIn.startLabel,
      stepperLabel: json?.stepperLabel ?? ThemeArt.builtIn.stepperLabel,
      timer: await _button(dir, 'timer', ThemeArt.builtIn.timer, warnings),
      counter: await _button(
        dir,
        'counter',
        ThemeArt.builtIn.counter,
        warnings,
      ),
      stepper: await _button(
        dir,
        'stepper',
        ThemeArt.builtIn.stepper,
        warnings,
      ),
      forwardButton: await _button(dir, 'forward', null, warnings),
      backButton: await _button(dir, 'back', null, warnings),
      forwardIcon: await _picture(dir, 'buttons', 'forward_icon', warnings),
      backIcon: await _picture(dir, 'buttons', 'back_icon', warnings),
      forwardMotion: json?.forwardMotion ?? ThemeArt.builtIn.forwardMotion,
      backMotion: json?.backMotion ?? ThemeArt.builtIn.backMotion,
      stepperMotion: json?.stepperMotion ?? ThemeArt.builtIn.stepperMotion,
      instructions:
          await _picture(dir, null, 'instructions', warnings) ??
          ThemeArt.builtIn.instructions,
    );

    final framesDir = _framesDir(dir);
    final found = await TemplateCatalog.loadFrom(
      DirectoryFrameFiles(framesDir),
      requireJson: true,
      onSkip: (_, problem) => warnings.add(problem),
    );
    final options = json?.frames ?? FrameOptions.none;
    var catalog = TemplateCatalog(options.apply(found.templates));
    if (catalog.templates.isEmpty) {
      if (found.templates.isNotEmpty) {
        warnings.add('Every frame is switched off; using the built-in frames.');
      } else if (await framesDir.exists()) {
        warnings.add('No usable frames in frames/; using the built-in frames.');
      }
      catalog = await TemplateCatalog.load(_bundle);
    }

    return LoadedTheme(
      id: id,
      name: json?.name ?? id,
      directory: dir,
      palette: (json?.palette ?? AppPalette.christmas).withFont(
        await _font(dir, warnings),
      ),
      art: art,
      catalog: catalog,
      timerSound:
          _firstFile(dir, 'sounds', 'timer', _soundExtensions) ??
          SoundService.timerAsset,
      shutterSound:
          _firstFile(dir, 'sounds', 'shutter', _soundExtensions) ??
          SoundService.shutterAsset,
      buttonSounds: {
        for (final kind in ButtonSound.values)
          if (_firstFile(dir, 'sounds', kind.name, _soundExtensions)
              case final file?)
            kind: file,
      },
      warnings: List.unmodifiable(warnings),
    );
  }

  // ---------------------------------------------------------------------------
  // Admin screen (step 26d)

  /// Every image in pack [id]'s `frames/`, in path order, with whether it
  /// can be offered and the pack's on/off and default settings.
  Future<List<PackFrame>> frames(String id) async {
    final dir = _packDir(id);
    final framesDir = _framesDir(dir);
    final options = (await _readJson(dir, []))?.frames ?? FrameOptions.none;
    final problems = <String, String>{};
    final catalog = await TemplateCatalog.loadFrom(
      DirectoryFrameFiles(framesDir),
      requireJson: true,
      onSkip: (path, problem) => problems[path] = problem,
    );
    final byPath = {
      for (final t in catalog.templates) ...{
        t.asset: t,
        if (t.printVersion != null) t.printVersion!.asset: t.printVersion!,
      },
    };
    final images =
        (await DirectoryFrameFiles(framesDir).list())
            .where(
              (f) =>
                  TemplateCatalog.imageExtensions.any(f.toLowerCase().endsWith),
            )
            .toList()
          // Each print version right after its frame.
          ..sort((a, b) {
            final byName = TemplateCatalog.screenName(a)
                .compareTo(TemplateCatalog.screenName(b));
            if (byName != 0) return byName;
            final byKind =
                (TemplateCatalog.isPrintVersion(a) ? 1 : 0) -
                (TemplateCatalog.isPrintVersion(b) ? 1 : 0);
            return byKind != 0 ? byKind : a.compareTo(b);
          });
    return [
      for (final path in images)
        PackFrame(
          path: path,
          template: byPath[path],
          problem: problems[path],
          hasJson:
              findFile(framesDir, [p.basename(_jsonPathFor(path))]) != null,
          on: !options.hidden.contains(TemplateCatalog.screenName(path)),
          isDefault: options.defaultFrame == TemplateCatalog.screenName(path),
          printOf: TemplateCatalog.isPrintVersion(path)
              ? TemplateCatalog.screenName(path)
              : null,
        ),
    ];
  }

  /// Pack [id]'s frame settings (all on, no default if unset).
  Future<FrameOptions> frameOptions(String id) async =>
      (await _readJson(_packDir(id), []))?.frames ?? FrameOptions.none;

  /// Saves [options] into pack [id]'s `theme.json`, keeping everything else
  /// in it. Throws [StateError] if `theme.json` exists but isn't valid
  /// (rather than overwriting the admin's colours).
  Future<void> saveFrameOptions(String id, FrameOptions options) async {
    final dir = _packDir(id);
    final file = File(
      findFile(dir, ['theme.json']) ?? p.join(dir.path, 'theme.json'),
    );
    var data = <String, Object?>{};
    if (await file.exists()) {
      try {
        final decoded = jsonDecode(await file.readAsString());
        if (decoded is! Map<String, Object?>) throw const FormatException();
        data = decoded;
      } on FormatException {
        throw StateError(
          'theme.json is not valid JSON; fix or delete it, then try again.',
        );
      }
    }
    if (options.isEmpty) {
      data.remove('frames');
    } else {
      data['frames'] = options.toJson();
    }
    await _writeAtomically(
      file,
      const JsonEncoder.withIndent('  ').convert(data),
    );
  }

  /// Writes the slot JSON for the frame image at [imagePath] (next to it,
  /// same name), e.g. after the admin confirmed detected slots.
  Future<void> saveSlots(String imagePath, int photos, List<List<int>> slots) =>
      _writeAtomically(File(_jsonPathFor(imagePath)), slotsJson(photos, slots));

  /// A new pack holding a copy of the built-in look (frames with their JSON,
  /// written from the layout for py-photobooth frames that have none;
  /// title background, button art, sounds, colours), named [name], as a
  /// starting point to edit. The folder name is [name] made safe and
  /// unique.
  Future<ThemePackInfo> createFromBuiltIn(String name) async {
    final title = name.trim().isEmpty ? 'New theme' : name.trim();
    final dir = await _newPackDir(title);
    Future<void> copy(String asset, String to) async {
      final data = await _bundle.load(asset);
      final file = File(p.join(dir.path, to));
      await file.parent.create(recursive: true);
      await file.writeAsBytes(data.buffer.asUint8List(), flush: true);
    }

    final bundled = await BundleFrameFiles(_bundle).list();
    for (final asset in bundled) {
      await copy(asset, p.join('frames', p.basename(asset)));
    }
    // Frames named by the py-photobooth rule have no JSON; packs need one.
    for (final t in (await TemplateCatalog.load(_bundle)).templates) {
      if (bundled.contains(_jsonPathFor(t.asset))) continue;
      await _writeAtomically(
        File(p.join(dir.path, 'frames', '${t.name}.json')),
        const JsonEncoder.withIndent('  ').convert({
          'photos': t.layout.photosToSelect,
          'slots': [
            for (final s in t.slots) [s.x, s.y, s.width, s.height],
          ],
          if (!t.layout.previewFull) 'preview': 'half',
        }),
      );
    }
    await copy(ThemeArt.instructionsAsset, 'instructions.png');
    // Keep the built-in sounds' own type (.m4a): the name says the format.
    await copy(
      SoundService.timerAsset,
      'sounds/timer${p.extension(SoundService.timerAsset)}',
    );
    await copy(
      SoundService.shutterAsset,
      'sounds/shutter${p.extension(SoundService.shutterAsset)}',
    );

    String hex(Color c) =>
        '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';
    const palette = AppPalette.christmas;
    await _writeAtomically(
      File(p.join(dir.path, 'theme.json')),
      const JsonEncoder.withIndent('  ').convert({
        'name': title,
        'colours': {
          'red': hex(palette.red),
          'gold': hex(palette.gold),
          'background': hex(palette.background),
        },
      }),
    );
    return ThemePackInfo(id: p.basename(dir.path), name: title, directory: dir);
  }

  /// `[root]/<slug of title>`, with `-2`, `-3`… if taken; created.
  Future<Directory> _newPackDir(String title) async {
    var slug = title
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    if (slug.isEmpty) slug = 'theme';
    await root.create(recursive: true);
    for (var n = 1; ; n++) {
      final dir = Directory(p.join(root.path, n == 1 ? slug : '$slug-$n'));
      if (!await dir.exists()) return dir.create();
    }
  }

  Directory _packDir(String id) {
    if (id.isEmpty || id.contains(RegExp(r'[/\\]')) || id.startsWith('.')) {
      throw ArgumentError.value(id, 'id', 'not a theme folder name');
    }
    return Directory(p.join(root.path, id));
  }

  static Directory _framesDir(Directory pack) =>
      findFolder(pack, 'frames') ?? Directory(p.join(pack.path, 'frames'));

  static String _jsonPathFor(String imagePath) =>
      '${p.withoutExtension(imagePath)}.json';

  static Future<void> _writeAtomically(File file, String text) async {
    await file.parent.create(recursive: true);
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(text, flush: true);
    await temp.rename(file.path);
  }

  static const _imageExtensions = ['.png', '.jpg', '.jpeg'];
  static const _soundExtensions = ['.wav', '.mp3', '.m4a'];
  static const _fontExtensions = ['.ttf', '.otf'];

  /// `<dir>/<folder>/<name>.<ext>` for the first extension that exists, in
  /// any capitals (`.PNG`).
  static String? _firstFile(
    Directory dir,
    String? folder,
    String name,
    List<String> extensions,
  ) {
    for (final ext in extensions) {
      final path = findFile(dir, [?folder, '$name$ext']);
      if (path != null) return path;
    }
    return null;
  }

  /// Parsed `theme.json`, or null if there is none or it is broken.
  static Future<_ThemeJson?> _readJson(
    Directory dir,
    List<String> warnings,
  ) async {
    final path = findFile(dir, ['theme.json']);
    if (path == null) return null;
    try {
      final data = jsonDecode(await File(path).readAsString());
      if (data is! Map<String, Object?>) {
        throw const FormatException('must be a JSON object');
      }
      return _ThemeJson.parse(data, warnings);
    } on FormatException catch (e) {
      warnings.add('theme.json is not valid: ${e.message}');
      return null;
    }
  }

  /// The pack's `[base]` picture (+ `[base]_4x3`), or null if there is none.
  static Future<AppBackground?> _background(
    Directory dir,
    String base,
    List<String> warnings, {
    bool showWhole = false,
  }) async {
    final variants = <BackgroundVariant>[];
    for (final name in [base, '${base}_4x3']) {
      final path = _firstFile(dir, null, name, _imageExtensions);
      if (path == null) continue;
      final size = await imageSize(path);
      if (size == null) {
        warnings.add('${p.basename(path)} could not be read.');
        continue;
      }
      variants.add(BackgroundVariant.file(path, size.aspectRatio));
    }
    return variants.isEmpty
        ? null
        : AppBackground(List.unmodifiable(variants), showWhole: showWhole);
  }

  /// The pack's `[folder/]name.{png,jpg,jpeg}` at any size (the app only
  /// scales it), or null if there is none or it can't be read (warning).
  static Future<ImageProvider?> _picture(
    Directory dir,
    String? folder,
    String name,
    List<String> warnings,
  ) async {
    final path = _firstFile(dir, folder, name, _imageExtensions);
    if (path == null) return null;
    if (await imageSize(path) == null) {
      final shown = folder == null
          ? p.basename(path)
          : '$folder/${p.basename(path)}';
      warnings.add('$shown could not be read; using the built-in.');
      return null;
    }
    return FileImage(File(path));
  }

  /// Registers the pack's `font.ttf` / `font.otf` and returns its family
  /// name, or null (built-in font) if there is none or it is broken.
  ///
  /// Every load gets a new family name: the engine can't unload or replace
  /// a font, so a font file replaced under the same name (then Reload) must
  /// be registered afresh. Each costs the font's size in memory until the
  /// app quits — fine for the few reloads an admin does.
  Future<String?> _font(Directory dir, List<String> warnings) async {
    final path = _firstFile(dir, null, 'font', _fontExtensions);
    if (path == null) return null;
    final name = p.basename(path);
    try {
      final bytes = await File(path).readAsBytes();
      if (!looksLikeFont(bytes)) {
        warnings.add(
          '$name is not a TrueType/OpenType font; using the built-in.',
        );
        return null;
      }
      final family = 'PhotoboothPackFont${++_fontLoads}';
      await _loadFont(family, bytes);
      return family;
    } catch (e) {
      warnings.add('$name could not be loaded ($e); using the built-in.');
      return null;
    }
  }

  static int _fontLoads = 0;

  static Future<void> _registerFont(String family, Uint8List bytes) =>
      (FontLoader(
        family,
      )..addFont(Future.value(ByteData.sublistView(bytes)))).load();

  /// Whether [bytes] start like a TrueType / OpenType font (or collection).
  /// The engine skips bad font data silently, so this is checked first.
  @visibleForTesting
  static bool looksLikeFont(Uint8List bytes) {
    if (bytes.length < 12) return false;
    final tag = String.fromCharCodes(bytes.sublist(0, 4));
    return tag == 'OTTO' ||
        tag == 'true' ||
        tag == 'ttcf' ||
        (bytes[0] == 0 && bytes[1] == 1 && bytes[2] == 0 && bytes[3] == 0);
  }

  /// `buttons/<name>.png` if it is exactly the required size, else
  /// [builtIn] (null = no art: the plain code-drawn look).
  static Future<ImageProvider?> _button(
    Directory dir,
    String name,
    ImageProvider? builtIn,
    List<String> warnings,
  ) async {
    final path = _firstFile(dir, 'buttons', name, const ['.png']);
    if (path == null) return builtIn;
    final size = await imageSize(path);
    final need = ThemeArt.sizes[name]!;
    if (size == null) {
      warnings.add('buttons/$name.png could not be read; using the built-in.');
      return builtIn;
    }
    if (size != need) {
      warnings.add(
        'buttons/$name.png is ${size.width.toInt()}×${size.height.toInt()} '
        'but must be ${need.width.toInt()}×${need.height.toInt()}; '
        'using the built-in.',
      );
      return builtIn;
    }
    return FileImage(File(path));
  }

  /// Pixel size of the image at [path], from its header only (no decode).
  /// Null if it is not a readable image.
  @visibleForTesting
  static Future<Size?> imageSize(String path) async {
    ui.ImmutableBuffer? buffer;
    ui.ImageDescriptor? descriptor;
    try {
      buffer = await ui.ImmutableBuffer.fromUint8List(
        await File(path).readAsBytes(),
      );
      descriptor = await ui.ImageDescriptor.encoded(buffer);
      return Size(descriptor.width.toDouble(), descriptor.height.toDouble());
    } catch (_) {
      return null;
    } finally {
      descriptor?.dispose();
      buffer?.dispose();
    }
  }
}

/// Registers font [bytes] under [family] with the engine (seam for tests).
typedef FontRegistrar = Future<void> Function(String family, Uint8List bytes);

/// A pack folder, as listed (not loaded).
@immutable
class ThemePackInfo {
  const ThemePackInfo({
    required this.id,
    required this.name,
    required this.directory,
  });

  /// Folder name; what settings store.
  final String id;

  /// `theme.json` "name", or the folder name.
  final String name;
  final Directory directory;
}

/// Everything the app uses from one theme, built-in parts filled in.
class LoadedTheme {
  const LoadedTheme({
    required this.id,
    required this.name,
    required this.palette,
    required this.art,
    required this.catalog,
    required this.timerSound,
    required this.shutterSound,
    required this.warnings,
    this.directory,
    this.buttonSounds = const {},
  });

  static const builtInName = 'Christmas (built-in)';

  /// Pack folder name; null = the built-in look.
  final String? id;
  final String name;
  final Directory? directory;
  final AppPalette palette;
  final ThemeArt art;
  final TemplateCatalog catalog;

  /// Asset path or file path, for [SoundService.load].
  final String timerSound;
  final String shutterSound;

  /// The pack's `sounds/forward|back|stepper.*` files; the built-in look has
  /// none (silent buttons).
  final Map<ButtonSound, String> buttonSounds;

  /// What was skipped or fell back, for the admin screen.
  final List<String> warnings;

  bool get isBuiltIn => id == null;

  LoadedTheme withWarnings(List<String> more) => LoadedTheme(
    id: id,
    name: name,
    directory: directory,
    palette: palette,
    art: art,
    catalog: catalog,
    timerSound: timerSound,
    shutterSound: shutterSound,
    buttonSounds: buttonSounds,
    warnings: List.unmodifiable([...warnings, ...more]),
  );
}

class _ThemeJson {
  _ThemeJson(
    this.name,
    this.palette,
    this.frames,
    this.startLabel,
    this.stepperLabel, {
    this.forwardMotion,
    this.backMotion,
    this.stepperMotion,
  });

  final String? name;
  final AppPalette? palette;
  final FrameOptions frames;

  /// The word on the START ribbon (`"startLabel"`), or null for START.
  final String? startLabel;

  /// The stepper's caption (`"stepperLabel"`), empty to hide it, or null
  /// for the built-in one.
  final String? stepperLabel;

  /// `"iconAnimation"` per button type; null = the default.
  final IconMotion? forwardMotion;
  final IconMotion? backMotion;
  final IconMotion? stepperMotion;

  /// The longest `"stepperLabel"` accepted; longer ones are ignored.
  static const maxStepperLabel = 60;

  /// The longest `"startLabel"` accepted; longer ones are ignored.
  static const maxStartLabel = 24;

  static _ThemeJson parse(Map<String, Object?> data, List<String> warnings) {
    final name = data['name'];
    if (name != null && name is! String) {
      warnings.add('theme.json: "name" must be text.');
    }
    final colours = data['colours'] ?? data['colors'];
    AppPalette? palette;
    if (colours is Map<String, Object?>) {
      palette = _palette(colours, warnings);
    } else if (colours != null) {
      warnings.add('theme.json: "colours" must be an object.');
    }
    final buttons = data['buttons'];
    IconMotion? forwardMotion, backMotion, stepperMotion;
    if (buttons is Map<String, Object?>) {
      palette = (palette ?? AppPalette.christmas).withButtons(
        forward: _buttonColours(buttons, 'forward', warnings),
        back: _buttonColours(buttons, 'back', warnings),
      );
      forwardMotion = _motion(buttons, 'forward', warnings);
      backMotion = _motion(buttons, 'back', warnings);
      stepperMotion = _motion(buttons, 'stepper', warnings);
    } else if (buttons != null) {
      warnings.add('theme.json: "buttons" must be an object.');
    }
    final text = name is String && name.trim().isNotEmpty ? name.trim() : null;
    final label = data['startLabel'];
    String? startLabel;
    if (label is String &&
        label.trim().isNotEmpty &&
        label.trim().length <= maxStartLabel) {
      startLabel = label.trim();
    } else if (label != null) {
      warnings.add(
        'theme.json: "startLabel" must be text of 1–$maxStartLabel '
        'characters; using START.',
      );
    }
    final caption = data['stepperLabel'];
    String? stepperLabel;
    if (caption is String && caption.trim().length <= maxStepperLabel) {
      stepperLabel = caption.trim();
    } else if (caption != null) {
      warnings.add(
        'theme.json: "stepperLabel" must be text of at most '
        '$maxStepperLabel characters; using '
        '"${ThemeArt.defaultStepperLabel}".',
      );
    }
    return _ThemeJson(
      text,
      palette,
      FrameOptions.parse(data['frames'], warnings),
      startLabel,
      stepperLabel,
      forwardMotion: forwardMotion,
      backMotion: backMotion,
      stepperMotion: stepperMotion,
    );
  }

  /// One button type's `"iconAnimation"`, or null (not set, or unknown).
  static IconMotion? _motion(
    Map<String, Object?> buttons,
    String type,
    List<String> warnings,
  ) {
    final given = buttons[type];
    final name = given is Map<String, Object?> ? given['iconAnimation'] : null;
    if (name == null) return null;
    final motion = name is String ? IconMotion.byName(name) : null;
    if (motion == null) {
      warnings.add(
        'theme.json: "buttons" → "$type" → "iconAnimation" must be one of '
        '${IconMotion.values.map((m) => m.name).join(', ')}.',
      );
    }
    return motion;
  }

  /// One button type's `{"fill", "text", "border"}`, each optional.
  static ButtonOverrides _buttonColours(
    Map<String, Object?> buttons,
    String type,
    List<String> warnings,
  ) {
    final given = buttons[type];
    if (given == null) return ButtonOverrides.none;
    if (given is! Map<String, Object?>) {
      warnings.add('theme.json: "buttons" → "$type" must be an object.');
      return ButtonOverrides.none;
    }
    Color? read(String key) {
      final value = given[key];
      if (value == null) return null;
      final colour = value is String ? parseHex(value) : null;
      if (colour == null) {
        warnings.add(
          'theme.json: "buttons" → "$type" → "$key" must be a colour like '
          '"#A12F35"; using the theme\'s own.',
        );
      }
      return colour;
    }

    return ButtonOverrides(
      fill: read('fill'),
      text: read('text'),
      border: read('border'),
    );
  }

  /// Given colours over [AppPalette.christmas]. Shades are derived only
  /// when red changes, so an unchanged red keeps the exact built-in shades.
  static AppPalette? _palette(
    Map<String, Object?> colours,
    List<String> warnings,
  ) {
    Color? read(String key) {
      final value = colours[key];
      if (value == null) return null;
      final colour = value is String ? parseHex(value) : null;
      if (colour == null) {
        warnings.add(
          'theme.json: "$key" must be a colour like "#A12F35"; '
          'using the built-in.',
        );
      }
      return colour;
    }

    const base = AppPalette.christmas;
    final red = read('red');
    final gold = read('gold');
    final background = read('background');
    if (red == null && gold == null && background == null) {
      return null;
    }
    final derived = AppPalette.fromBase(
      red: red ?? base.red,
      gold: gold ?? base.gold,
      background: background ?? base.background,
    );
    return red != null
        ? derived
        : AppPalette(
            red: base.red,
            redHover: base.redHover,
            redPressed: base.redPressed,
            gold: derived.gold,
            background: derived.background,
          );
  }
}

/// `#RRGGBB` or `RRGGBB` (case-insensitive) → an opaque colour; else null.
Color? parseHex(String text) {
  final match = RegExp(r'^#?([0-9a-fA-F]{6})$').firstMatch(text.trim());
  if (match == null) return null;
  return Color(0xFF000000 | int.parse(match.group(1)!, radix: 16));
}

/// A pack's frame settings from the admin screen, in `theme.json`:
///
/// ```json
/// "frames": {"hidden": ["name", …], "default": "name"}
/// ```
///
/// Frames are named by file name without extension ([FrameTemplate.name]).
@immutable
class FrameOptions {
  const FrameOptions({this.hidden = const {}, this.defaultFrame});

  static const none = FrameOptions();

  /// Frames not offered to guests.
  final Set<String> hidden;

  /// Shown first, so it is preselected (else path order decides).
  final String? defaultFrame;

  bool get isEmpty => hidden.isEmpty && defaultFrame == null;

  /// [templates] without the hidden ones, the default first.
  List<FrameTemplate> apply(List<FrameTemplate> templates) {
    final shown = [
      for (final t in templates)
        if (!hidden.contains(t.name)) t,
    ];
    final first = shown.where((t) => t.name == defaultFrame);
    return [...first, ...shown.where((t) => t.name != defaultFrame)];
  }

  FrameOptions withFrame(String name, {bool? on, bool? isDefault}) {
    final hidden = {...this.hidden};
    if (on == true) hidden.remove(name);
    if (on == false) hidden.add(name);
    var defaultFrame = this.defaultFrame;
    if (isDefault == true) defaultFrame = name;
    if (isDefault == false && defaultFrame == name) defaultFrame = null;
    return FrameOptions(hidden: hidden, defaultFrame: defaultFrame);
  }

  Map<String, Object> toJson() => {
    if (hidden.isNotEmpty) 'hidden': (hidden.toList()..sort()),
    'default': ?defaultFrame,
  };

  static FrameOptions parse(Object? value, List<String> warnings) {
    if (value == null) return none;
    if (value is! Map<String, Object?>) {
      warnings.add('theme.json: "frames" must be an object.');
      return none;
    }
    final hidden = value['hidden'];
    final defaultFrame = value['default'];
    final ok =
        (hidden == null ||
            (hidden is List && hidden.every((e) => e is String))) &&
        (defaultFrame == null || defaultFrame is String);
    if (!ok) {
      warnings.add(
        'theme.json: "frames" settings are not valid; all frames are on.',
      );
      return none;
    }
    return FrameOptions(
      hidden: {...?(hidden as List?)?.cast<String>()},
      defaultFrame: defaultFrame as String?,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is FrameOptions &&
      setEquals(other.hidden, hidden) &&
      other.defaultFrame == defaultFrame;

  @override
  int get hashCode =>
      Object.hash(Object.hashAllUnordered(hidden), defaultFrame);
}

/// One image in a pack's `frames/`, for the admin screen.
@immutable
class PackFrame {
  const PackFrame({
    required this.path,
    required this.template,
    required this.problem,
    required this.hasJson,
    required this.on,
    required this.isDefault,
    this.printOf,
  });

  final String path;

  /// For a frame's print version (`Snow.print.png`), the frame's name
  /// (`Snow`); null for a frame. On/off and default are the frame's.
  final String? printOf;

  bool get isPrintVersion => printOf != null;

  /// The loaded frame (slots as in its JSON), or null if it
  /// can't be offered (see [problem]).
  final FrameTemplate? template;

  /// Why it can't be offered, e.g. no JSON yet or the wrong size.
  final String? problem;
  final bool hasJson;
  final bool on;
  final bool isDefault;

  /// File name without extension; the key in [FrameOptions].
  String get name => p.basenameWithoutExtension(path);

  /// Whether guests see it (a print version never is on its own).
  bool get offered => !isPrintVersion && template != null && on;
}
