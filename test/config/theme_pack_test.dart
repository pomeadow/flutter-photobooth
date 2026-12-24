import 'dart:convert';
import 'dart:io';

import 'package:flutter_photobooth/config/templates.dart';
import 'package:flutter_photobooth/config/theme_pack.dart';
import 'package:flutter_photobooth/services/composite_service.dart';
import 'package:flutter_photobooth/services/sound_service.dart';
import 'package:flutter_photobooth/theme/app_palette.dart';
import 'package:flutter_photobooth/theme/theme_art.dart';
import 'package:flutter_photobooth/widgets/icon_motion.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../support/fake_bundle.dart';
import 'templates_test.dart' show sidecar;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory root;
  late ThemeLibrary library;

  setUp(() {
    root = Directory.systemTemp.createTempSync('themes_');
    library = ThemeLibrary(root, bundle: legacyFrameBundle());
  });
  tearDown(() => root.deleteSync(recursive: true));

  /// Writes [files] (path → String or bytes) into pack [id].
  Directory pack(String id, Map<String, Object> files) {
    final dir = Directory(p.join(root.path, id))..createSync();
    for (final MapEntry(:key, :value) in files.entries) {
      final file = File(p.join(dir.path, key))
        ..parent.createSync(recursive: true);
      if (value is String) {
        file.writeAsStringSync(value);
      } else {
        file.writeAsBytesSync(value as List<int>);
      }
    }
    return dir;
  }

  group('built-in', () {
    test('null or empty id = the built-in look', () async {
      for (final id in [null, '']) {
        final theme = await library.load(id);
        expect(theme.isBuiltIn, isTrue);
        expect(theme.name, LoadedTheme.builtInName);
        expect(theme.palette, AppPalette.christmas);
        expect(theme.art, ThemeArt.builtIn);
        expect(theme.catalog.templates.length, 2);
        expect(theme.timerSound, SoundService.timerAsset);
        expect(theme.shutterSound, SoundService.shutterAsset);
        expect(theme.warnings, isEmpty);
      }
    });

    test('a missing pack falls back with a warning', () async {
      final theme = await library.load('gone');
      expect(theme.isBuiltIn, isTrue);
      expect(theme.warnings.single, contains('"gone" was not found'));
    });

    test('ids with path separators are refused', () async {
      pack('a', {});
      final theme = await library.load('a/../a');
      expect(theme.isBuiltIn, isTrue);
      expect(theme.warnings, isNotEmpty);
    });
  });

  group('list', () {
    test('folders by name, with theme.json names', () async {
      pack('b_wedding', {
        'theme.json': jsonEncode({'name': 'Wedding'}),
      });
      pack('a_plain', {});
      pack('.hidden', {});
      File(p.join(root.path, 'stray.txt')).writeAsStringSync('x');

      final packs = await library.list();
      expect(packs.map((e) => e.id), ['a_plain', 'b_wedding']);
      expect(packs.map((e) => e.name), ['a_plain', 'Wedding']);
    });

    test('a missing root lists nothing', () async {
      final lib = ThemeLibrary(Directory(p.join(root.path, 'nope')));
      expect(await lib.list(), isEmpty);
    });
  });

  group('an empty pack', () {
    test('is entirely built-in, named after its folder', () async {
      pack('empty', {});
      final theme = await library.load('empty');
      expect(theme.isBuiltIn, isFalse);
      expect(theme.id, 'empty');
      expect(theme.name, 'empty');
      expect(theme.palette, AppPalette.christmas);
      expect(theme.art, ThemeArt.builtIn);
      expect(theme.catalog.templates.length, 2, reason: 'built-in frames');
      expect(theme.timerSound, SoundService.timerAsset);
      expect(theme.warnings, isEmpty);
    });
  });

  group('colours', () {
    test('all three from theme.json; shades derived from red', () async {
      pack('blue', {
        'theme.json': jsonEncode({
          'name': 'Blue',
          'colours': {
            'red': '#1E3A8A',
            'gold': 'c0c0c0',
            'background': '#EEF2FF',
          },
        }),
      });
      final theme = await library.load('blue');
      expect(theme.name, 'Blue');
      expect(theme.palette.red, const Color(0xFF1E3A8A));
      expect(theme.palette.gold, const Color(0xFFC0C0C0));
      expect(theme.palette.background, const Color(0xFFEEF2FF));
      expect(
        theme.palette.redHover,
        AppPalette.shade(const Color(0xFF1E3A8A), AppPalette.hoverLightness),
      );
      expect(theme.warnings, isEmpty);
    });

    test('"colors" spelling; missing and bad ones stay built-in', () async {
      pack('partial', {
        'theme.json': jsonEncode({
          'colors': {'gold': '#FFFFFF', 'background': 'green'},
        }),
      });
      final theme = await library.load('partial');
      const base = AppPalette.christmas;
      expect(theme.palette.gold, const Color(0xFFFFFFFF));
      expect(theme.palette.background, base.background);
      expect(theme.palette.red, base.red);
      expect(theme.palette.redHover, base.redHover, reason: 'red unchanged');
      expect(theme.warnings.single, contains('"background"'));
    });

    test('broken theme.json → warning, built-in colours', () async {
      pack('broken', {'theme.json': '{"name": '});
      final theme = await library.load('broken');
      expect(theme.name, 'broken');
      expect(theme.palette, AppPalette.christmas);
      expect(theme.warnings.single, contains('theme.json is not valid'));
    });
  });

  group('buttons', () {
    test('colours per type; unset ones follow the theme', () async {
      pack('btn', {
        'theme.json': jsonEncode({
          'colours': {'red': '#1E3A8A'},
          'buttons': {
            'forward': {
              'fill': '#112233',
              'text': '#FFFFFF',
              'border': '#445566',
            },
            'back': {'text': '#778899'},
          },
        }),
      });
      final theme = await library.load('btn');
      final main = theme.palette.forwardButton;
      expect(main.fill, const Color(0xFF112233));
      expect(main.text, const Color(0xFFFFFFFF));
      expect(main.border, const Color(0xFF445566));
      final quiet = theme.palette.backButton;
      expect(quiet.text, const Color(0xFF778899));
      expect(quiet.fill, theme.palette.background);
      expect(theme.palette.red, const Color(0xFF1E3A8A));
      expect(theme.warnings, isEmpty);
    });

    test('bad values → the theme\'s own + warnings', () async {
      pack('bad', {
        'theme.json': jsonEncode({
          'buttons': {
            'forward': {'fill': 'blue'},
            'back': 7,
          },
        }),
      });
      final theme = await library.load('bad');
      expect(theme.palette, AppPalette.christmas);
      expect(theme.warnings, hasLength(2));

      pack('bad2', {
        'theme.json': jsonEncode({'buttons': []}),
      });
      expect((await library.load('bad2')).warnings, hasLength(1));
    });

    test('pictures must be 480×160', () async {
      final dir = pack('pic', {
        'buttons/forward.png': frameImage(480, 160),
        'buttons/back.png': frameImage(300, 100),
      });
      final theme = await library.load('pic');
      expect(
        (theme.art.forwardButton as FileImage).file.path,
        p.join(dir.path, 'buttons', 'forward.png'),
      );
      expect(theme.art.backButton, isNull);
      expect(theme.warnings.single, contains('must be 480×160'));
    });
  });

  group('button icons', () {
    test('any size, with a motion per type', () async {
      final dir = pack('icons', {
        'buttons/forward_icon.png': frameImage(70, 90),
        'theme.json': jsonEncode({
          'buttons': {
            'forward': {'iconAnimation': 'swing'},
            'stepper': {'iconAnimation': 'Bounce'},
          },
        }),
      });
      final theme = await library.load('icons');
      expect(
        (theme.art.forwardIcon as FileImage).file.path,
        p.join(dir.path, 'buttons', 'forward_icon.png'),
      );
      expect(theme.art.backIcon, isNull);
      expect(theme.art.forwardMotion, IconMotion.swing);
      expect(theme.art.backMotion, IconMotion.pulse, reason: 'default');
      expect(theme.art.stepperMotion, IconMotion.bounce);
      expect(theme.warnings, isEmpty);
    });

    test('an unknown motion → the default + a warning', () async {
      pack('typo', {
        'theme.json': jsonEncode({
          'buttons': {
            'forward': {'iconAnimation': 'wobble'},
          },
        }),
      });
      final theme = await library.load('typo');
      expect(theme.art.forwardMotion, IconMotion.pulse);
      expect(theme.warnings.single, contains('swing'));
    });
  });

  test('parseHex', () {
    expect(parseHex('#a12f35'), const Color(0xFFA12F35));
    expect(parseHex(' A12F35 '), const Color(0xFFA12F35));
    expect(parseHex('#A12F3'), isNull);
    expect(parseHex('#A12F35FF'), isNull);
    expect(parseHex('red'), isNull);
  });

  group('art', () {
    test('right-sized buttons are used; wrong-sized fall back', () async {
      final dir = pack('art', {
        'buttons/stepper.png': frameImage(252, 300),
        'buttons/timer.png': frameImage(400, 600),
        'buttons/counter.png': 'not an image',
      });
      final theme = await library.load('art');
      final art = theme.art;
      expect(
        (art.stepper as FileImage).file.path,
        p.join(dir.path, 'buttons', 'stepper.png'),
      );
      expect(art.timer, ThemeArt.builtIn.timer);
      expect(art.counter, isNull, reason: 'unreadable → built-in = no art');
      expect(art.start, ThemeArt.builtIn.start, reason: 'not in the pack');
      expect(theme.warnings, hasLength(2));
      expect(
        theme.warnings,
        contains(contains('timer.png is 400×600 but must be 474×720')),
      );
      expect(theme.warnings, contains(contains('counter.png could not be')));
    });

    test(
      'START picture: any size replaces the ribbon; unreadable → none',
      () async {
        final dir = pack('start', {
          'buttons/start.png': frameImage(900, 300), // any size
        });
        final theme = await library.load('start');
        expect(
          (theme.art.start as FileImage).file.path,
          p.join(dir.path, 'buttons', 'start.png'),
        );
        expect(theme.warnings, isEmpty);

        pack('badstart', {'buttons/start.png': 'not an image'});
        final bad = await library.load('badstart');
        expect(bad.art.start, isNull, reason: 'the ribbon');
        expect(bad.warnings.single, contains('buttons/start.png could not'));
      },
    );

    test('startLabel: the ribbon word; bad values → START + warning', () async {
      pack('label', {
        'theme.json': jsonEncode({'startLabel': '  Tap to begin '}),
      });
      expect((await library.load('label')).art.startLabel, 'Tap to begin');

      for (final (id, value) in [
        ('label2', 42),
        ('label3', '   '),
        ('label4', 'x' * 25),
      ]) {
        pack(id, {
          'theme.json': jsonEncode({'startLabel': value}),
        });
        final theme = await library.load(id);
        expect(theme.art.startLabel, 'START', reason: '$value');
        expect(theme.warnings.single, contains('"startLabel"'));
      }
      expect((await library.load(null)).art.startLabel, 'START');
    });

    test('stepperLabel: the caption; empty hides it; bad → built-in', () async {
      for (final (id, value, want, warnings) in [
        ('cap1', ' How many? ', 'How many?', 0),
        ('cap2', '', '', 0),
        ('cap3', 42, ThemeArt.defaultStepperLabel, 1),
        ('cap4', 'x' * 61, ThemeArt.defaultStepperLabel, 1),
      ]) {
        pack(id, {
          'theme.json': jsonEncode({'stepperLabel': value}),
        });
        final theme = await library.load(id);
        expect(theme.art.stepperLabel, want, reason: '$value');
        expect(theme.warnings, hasLength(warnings), reason: '$value');
      }
    });

    test('backgrounds keep their aspect ratio; jpg allowed', () async {
      final dir = pack('bg', {
        'background.jpg': frameImage(320, 180, jpg: true),
        'background_4x3.png': frameImage(400, 300),
      });
      final theme = await library.load('bg');
      final variants = theme.art.titleBackground!.variants;
      expect(variants.map((v) => v.file), [
        p.join(dir.path, 'background.jpg'),
        p.join(dir.path, 'background_4x3.png'),
      ]);
      expect(variants.map((v) => v.aspectRatio), [16 / 9, 4 / 3]);
      expect(
        theme.art.titleBackground!.forAspectRatio(1366 / 1024).file,
        endsWith('background_4x3.png'),
      );
      expect(variants.first.image, isA<FileImage>());
    });

    test('capitals in file names do not matter', () async {
      pack('caps', {
        'Theme.JSON': '{"name": "Caps"}',
        'background_screens_4x3.PNG': frameImage(400, 300),
        'Sounds/Timer.WAV': 'x',
        'Frames/Snow.PNG': frameImage(1200, 1800),
        'Frames/snow.JSON': sidecar(),
      });
      final theme = await library.load('caps');
      expect(theme.name, 'Caps');
      expect(theme.art.screensBackground!.variants, hasLength(1));
      expect(theme.timerSound.toLowerCase(), endsWith('timer.wav'));
      expect(theme.catalog.templates.single.name, 'Snow');
      expect(theme.warnings, isEmpty);
    });

    test('background_screens: its own picture; plain without one', () async {
      final dir = pack('screens', {
        'background_screens.png': frameImage(320, 180),
        'background_screens_4x3.jpg': frameImage(400, 300, jpg: true),
      });
      final theme = await library.load('screens');
      expect(theme.art.screensBackground!.showWhole, isTrue);
      expect(theme.art.screensBackground!.variants.map((v) => v.file), [
        p.join(dir.path, 'background_screens.png'),
        p.join(dir.path, 'background_screens_4x3.jpg'),
      ]);
      expect(theme.art.titleBackground, ThemeArt.builtIn.titleBackground);
      expect(theme.warnings, isEmpty);

      pack('titleonly', {'background.png': frameImage(320, 180)});
      final plain = await library.load('titleonly');
      expect(plain.art.screensBackground, isNull);
      expect(plain.art.titleBackground!.showWhole, isFalse);

      pack('badscreens', {'background_screens.png': 'nope'});
      final bad = await library.load('badscreens');
      expect(bad.art.screensBackground, isNull);
      expect(bad.warnings.single, contains('background_screens.png'));
      expect(ThemeArt.builtIn.screensBackground, isNull);
    });

    test(
      'instructions: any size from the pack; unreadable falls back',
      () async {
        final dir = pack('howto', {
          'instructions.jpg': frameImage(300, 200, jpg: true),
        });
        final theme = await library.load('howto');
        expect(
          (theme.art.instructions as FileImage).file.path,
          p.join(dir.path, 'instructions.jpg'),
        );
        expect(theme.warnings, isEmpty);

        pack('badhowto', {'instructions.png': 'nope'});
        final bad = await library.load('badhowto');
        expect(bad.art.instructions, ThemeArt.builtIn.instructions);
        expect(bad.warnings.single, contains('instructions.png'));

        expect(
          (await library.load('art')).art.instructions,
          ThemeArt.builtIn.instructions,
          reason: 'none in the pack',
        );
      },
    );

    test('an unreadable background falls back', () async {
      pack('badbg', {'background.png': 'nope'});
      final theme = await library.load('badbg');
      expect(theme.art.titleBackground, ThemeArt.builtIn.titleBackground);
      expect(theme.warnings.single, contains('background.png'));
    });
  });

  group('frames', () {
    test('frames with JSON replace the built-in ones', () async {
      final dir = pack('frames', {
        'frames/b.png': frameImage(1200, 1800),
        'frames/b.json': sidecar(),
        'frames/a.jpg': frameImage(1200, 1800, jpg: true),
        'frames/a.json': sidecar(),
      });
      final theme = await library.load('frames');
      final names = theme.catalog.templates.map((t) => t.name);
      expect(names, ['a', 'b']);
      final t = theme.catalog.templates.first;
      expect(t.asset, p.join(dir.path, 'frames', 'a.jpg'));
      expect(t.files, isA<DirectoryFrameFiles>());
      expect(t.swatchAsset, isNull);
      expect(theme.warnings, isEmpty);
    });

    test('a frame without JSON is skipped, not guessed', () async {
      pack('nojson', {
        'frames/ok.png': frameImage(1200, 1800),
        'frames/ok.json': sidecar(),
        'frames/photo_frame_vertical_09.png': frameImage(1200, 1800),
      });
      final theme = await library.load('nojson');
      expect(theme.catalog.templates.map((t) => t.name), ['ok']);
      expect(
        theme.warnings.single,
        contains('frames/photo_frame_vertical_09.png has no'),
      );
    });

    test('bad frames are listed; none usable → built-in', () async {
      pack('bad', {
        'frames/small.png': frameImage(600, 900),
        'frames/small.json': sidecar(),
        'frames/broken.png': frameImage(1200, 1800),
        'frames/broken.json': '{',
        'frames/junk.png': 'not a png',
        'frames/junk.json': sidecar(),
      });
      final theme = await library.load('bad');
      expect(theme.catalog.templates.length, 2, reason: 'built-in frames');
      expect(theme.warnings, hasLength(4));
      expect(theme.warnings, contains(contains('small.png is 600×900')));
      expect(theme.warnings, contains(contains('frames/broken.json')));
      expect(theme.warnings, contains(contains('frames/junk.png could not')));
      expect(theme.warnings.last, contains('No usable frames'));
    });

    test('a pack frame composes from its file', () async {
      pack('compose', {
        'frames/a.png': frameImage(1200, 1800),
        'frames/a.json': sidecar(),
      });
      final theme = await library.load('compose');
      final photo = File(p.join(root.path, 'photo.png'))
        ..writeAsBytesSync(frameImage(640, 480));
      // Bundle has no such asset: the frame must come from the file.
      final composer = CompositeService(bundle: FakeBundle({}));
      final image = await composer.compose(theme.catalog.templates.single, [
        photo.path,
      ]);
      expect((image.width, image.height), (1200, 1800));
      image.dispose();
      composer.clearCache();
    });
  });

  group('sounds', () {
    test('pack sound files, by any supported extension', () async {
      final dir = pack('sounds', {
        'sounds/timer.mp3': [1, 2, 3],
        'sounds/shutter.wav': [1, 2, 3],
      });
      final theme = await library.load('sounds');
      expect(theme.timerSound, p.join(dir.path, 'sounds', 'timer.mp3'));
      expect(theme.shutterSound, p.join(dir.path, 'sounds', 'shutter.wav'));
      expect(theme.buttonSounds, isEmpty, reason: 'none given');
    });

    test(
      'button sounds: forward, back, stepper, select; none built in',
      () async {
        final dir = pack('buttons', {
          'sounds/stepper.m4a': [1, 2, 3],
          'sounds/back.wav': [1, 2, 3],
          'sounds/select.mp3': [1, 2, 3],
        });
        final theme = await library.load('buttons');
        expect(theme.buttonSounds, {
          ButtonSound.stepper: p.join(dir.path, 'sounds', 'stepper.m4a'),
          ButtonSound.back: p.join(dir.path, 'sounds', 'back.wav'),
          ButtonSound.select: p.join(dir.path, 'sounds', 'select.mp3'),
        });
        expect((await library.loadBuiltIn()).buttonSounds, isEmpty);
      },
    );
  });

  group('font', () {
    final dynaPuff = File('assets/fonts/DynaPuff.ttf').readAsBytesSync();

    test('no font file = the built-in font', () async {
      pack('plain', {'theme.json': '{"name": "Plain"}'});
      final theme = await library.load('plain');
      expect(theme.palette.fontFamily, isNull);
      expect(theme.palette.font, 'DynaPuff');
    });

    test('font.ttf is registered under a new family on every load', () async {
      final loaded = <String>[];
      library = ThemeLibrary(
        root,
        bundle: legacyFrameBundle(),
        loadFont: (family, bytes) async {
          expect(bytes, dynaPuff);
          loaded.add(family);
        },
      );
      pack('fonty', {'font.ttf': dynaPuff});
      final first = await library.load('fonty');
      final second = await library.load('fonty');
      expect(first.warnings, isEmpty);
      expect(loaded, [first.palette.fontFamily, second.palette.fontFamily]);
      expect(loaded.toSet(), hasLength(2), reason: 'a replaced file reloads');
      expect(first.palette.text.button.fontFamily, first.palette.fontFamily);
    });

    test('font.otf too; the real engine registration works', () async {
      pack('otf', {'font.otf': dynaPuff});
      final theme = await library.load('otf');
      expect(theme.warnings, isEmpty);
      expect(theme.palette.fontFamily, startsWith('PhotoboothPackFont'));
    });

    test('not a font → warning, built-in font', () async {
      pack('bad', {'font.ttf': utf8.encode('this is not a font at all')});
      final theme = await library.load('bad');
      expect(theme.palette.fontFamily, isNull);
      expect(theme.warnings.single, contains('font.ttf is not a TrueType'));
    });

    test('a failed registration → warning, built-in font', () async {
      library = ThemeLibrary(
        root,
        bundle: legacyFrameBundle(),
        loadFont: (_, _) async => throw StateError('boom'),
      );
      pack('fails', {'font.ttf': dynaPuff});
      final theme = await library.load('fails');
      expect(theme.palette.fontFamily, isNull);
      expect(theme.warnings.single, contains('could not be loaded'));
    });

    test('the pack colours are kept with the font', () async {
      pack('both', {
        'theme.json': jsonEncode({
          'colours': {'red': '#1E3A8A'},
        }),
        'font.ttf': dynaPuff,
      });
      final theme = await library.load('both');
      expect(theme.palette.red, const Color(0xFF1E3A8A));
      expect(theme.palette.fontFamily, isNotNull);
    });
  });

  group('frame options', () {
    Map<String, Object> threeFrames() => {
      'frames/a.png': frameImage(1200, 1800),
      'frames/a.json': sidecar(),
      'frames/b.png': frameImage(1200, 1800),
      'frames/b.json': sidecar(),
      'frames/c.png': frameImage(1200, 1800),
      'frames/c.json': sidecar(),
    };

    test('hidden, default first on load; slots as in the JSON', () async {
      pack('opts', {
        ...threeFrames(),
        'theme.json': jsonEncode({
          'frames': {
            'hidden': ['b'],
            'default': 'c',
          },
        }),
      });
      final theme = await library.load('opts');
      final names = theme.catalog.templates.map((t) => t.name);
      expect(names, ['c', 'a']);
      for (final t in theme.catalog.templates) {
        // sidecar slot 1 is (40, 80, 500, 330).
        expect(t.slots.first, const PhotoSlot(40, 80, 500, 330));
      }
      expect(theme.warnings, isEmpty);
    });

    test('every frame off → built-in frames + warning', () async {
      pack('alloff', {
        ...threeFrames(),
        'theme.json': jsonEncode({
          'frames': {
            'hidden': ['a', 'b', 'c'],
          },
        }),
      });
      final theme = await library.load('alloff');
      expect(theme.catalog.templates.length, 2, reason: 'built-in');
      expect(theme.warnings.single, contains('switched off'));
    });

    test('bad "frames" settings → all on + warning', () async {
      pack('badopts', {
        ...threeFrames(),
        'theme.json': jsonEncode({
          'frames': {'hidden': 'a'},
        }),
      });
      final theme = await library.load('badopts');
      expect(theme.catalog.templates.length, 3);
      expect(theme.warnings.single, contains('"frames"'));
    });

    test('withFrame / toJson / parse round trip', () {
      final o = FrameOptions.none
          .withFrame('b', on: false)
          .withFrame('c', isDefault: true);
      expect(o.toJson(), {
        'hidden': ['b'],
        'default': 'c',
      });
      expect(FrameOptions.parse(o.toJson(), []), o);
      final back = o.withFrame('b', on: true).withFrame('c', isDefault: false);
      expect(back.isEmpty, isTrue);
      expect(back.toJson(), isEmpty);
    });

    test('saveFrameOptions keeps the rest of theme.json', () async {
      final dir = pack('save', {
        ...threeFrames(),
        'theme.json': jsonEncode({
          'name': 'Keep me',
          'colours': {'red': '#112233'},
        }),
      });
      await library.saveFrameOptions(
        'save',
        FrameOptions.none.withFrame('a', on: false),
      );
      final json = jsonDecode(
        File(p.join(dir.path, 'theme.json')).readAsStringSync(),
      );
      expect(json['name'], 'Keep me');
      expect(json['colours'], {'red': '#112233'});
      expect(json['frames'], {
        'hidden': ['a'],
      });
      expect(
        await library.frameOptions('save'),
        FrameOptions.none.withFrame('a', on: false),
      );

      // All back to defaults removes the key.
      await library.saveFrameOptions('save', FrameOptions.none);
      final cleared = jsonDecode(
        File(p.join(dir.path, 'theme.json')).readAsStringSync(),
      );
      expect(cleared.containsKey('frames'), isFalse);
    });

    test('saveFrameOptions creates theme.json; refuses a broken one', () async {
      final dir = pack('fresh', threeFrames());
      await library.saveFrameOptions(
        'fresh',
        FrameOptions.none.withFrame('b', isDefault: true),
      );
      expect(
        File(p.join(dir.path, 'theme.json')).readAsStringSync(),
        contains('"default": "b"'),
      );

      pack('brokenjson', {'theme.json': '{nope'});
      expect(
        () => library.saveFrameOptions('brokenjson', FrameOptions.none),
        throwsStateError,
      );
    });

    test('pack ids with separators are refused', () {
      expect(() => library.frames('../x'), throwsArgumentError);
      expect(() => library.frames(''), throwsArgumentError);
    });
  });

  group('admin frame list', () {
    test('every image with its state', () async {
      pack('list', {
        'frames/a.png': frameImage(1200, 1800),
        'frames/a.json': sidecar(),
        'frames/b.png': frameImage(1200, 1800),
        'frames/small.png': frameImage(600, 900),
        'frames/small.json': sidecar(),
        'frames/notes.txt': 'ignored',
        'theme.json': jsonEncode({
          'frames': {
            'hidden': ['a'],
          },
        }),
      });
      final frames = await library.frames('list');
      expect(frames.map((f) => f.name), ['a', 'b', 'small']);

      final [a, b, small] = frames;
      expect(a.template, isNotNull);
      expect(a.on, isFalse);
      expect(a.offered, isFalse);
      expect(a.template!.slots.first, const PhotoSlot(40, 80, 500, 330));

      expect(b.template, isNull);
      expect(b.hasJson, isFalse);
      expect(b.problem, contains('has no'));

      expect(small.template, isNull);
      expect(small.hasJson, isTrue);
      expect(small.problem, contains('600×900'));
    });

    test('saveSlots writes the JSON; the frame is then offered', () async {
      final dir = pack('slots', {'frames/new.png': frameImage(1200, 1800)});
      expect(
        (await library.load('slots')).catalog.templates.first.name,
        isNot('new'),
      );

      await library.saveSlots(p.join(dir.path, 'frames', 'new.png'), 4, [
        for (final s in [
          [40, 80, 500, 330],
          [40, 450, 500, 330],
          [40, 820, 500, 330],
          [40, 1190, 500, 330],
        ])
          s,
      ]);
      expect(File(p.join(dir.path, 'frames', 'new.json')).existsSync(), isTrue);
      final theme = await library.load('slots');
      expect(theme.catalog.templates.single.name, 'new');
      expect(theme.catalog.templates.single.layout.photosToSelect, 4);
      expect(theme.warnings, isEmpty);
    });
  });

  group('print versions', () {
    const printSlots = [
      [60, 100, 480, 310],
      [60, 460, 480, 310],
      [60, 820, 480, 310],
      [60, 1180, 480, 310],
      [660, 100, 480, 310],
      [660, 460, 480, 310],
      [660, 820, 480, 310],
      [660, 1180, 480, 310],
    ];

    Map<String, Object> files() => {
      'frames/a.png': frameImage(1200, 1800),
      'frames/a.json': sidecar(),
      'frames/a.print.png': frameImage(1200, 1800),
      'frames/a.print.json': sidecar(slots: printSlots),
      'frames/b.png': frameImage(1200, 1800),
      'frames/b.json': sidecar(),
      'frames/b.print.png': frameImage(1200, 1800),
    };

    test(
      'loaded with the frame; options by the frame name; slots as in the JSONs',
      () async {
        pack('pv', {
          ...files(),
          'theme.json': jsonEncode({
            'frames': {'default': 'a'},
          }),
        });
        final theme = await library.load('pv');
        // b's print version has no JSON yet: b is left out, with a warning.
        final a = theme.catalog.templates.single;
        expect(a.name, 'a');
        expect(a.slots.first, const PhotoSlot(40, 80, 500, 330));
        expect(a.forPrint.slots.first, const PhotoSlot(60, 100, 480, 310));
        expect(theme.warnings.join(), contains('b.print'));
      },
    );

    test('admin list: each print version under its frame', () async {
      pack('pvlist', files());
      final frames = await library.frames('pvlist');
      expect(frames.map((f) => f.name), ['a', 'a.print', 'b', 'b.print']);
      final [a, aPrint, b, bPrint] = frames;
      expect(a.printOf, isNull);
      expect(a.offered, isTrue);
      expect(aPrint.printOf, 'a');
      expect(aPrint.template, isNotNull);
      expect(aPrint.offered, isFalse, reason: 'never a frame on its own');
      expect(b.template, isNull, reason: 'its print version is not ready');
      expect(b.problem, contains('b.print'));
      expect(bPrint.printOf, 'b');
      expect(bPrint.hasJson, isFalse);
    });
  });

  group('createFromBuiltIn', () {
    test('copies the built-in look into a new, uniquely named pack', () async {
      final bundle = FakeBundle({
        ...legacyFrameBundle().files,
        ThemeArt.instructionsAsset: frameImage(30, 20),
        SoundService.timerAsset: [1],
        SoundService.shutterAsset: [2],
      });
      final lib = ThemeLibrary(root, bundle: bundle);

      final pack = await lib.createFromBuiltIn('  Wedding 2027! ');
      expect(pack.id, 'wedding-2027');
      expect(pack.name, 'Wedding 2027!');
      final again = await lib.createFromBuiltIn('Wedding 2027!');
      expect(again.id, 'wedding-2027-2');
      expect((await lib.createFromBuiltIn('!!!')).id, 'theme');

      final files = pack.directory
          .listSync(recursive: true)
          .whereType<File>()
          .map((f) => p.relative(f.path, from: pack.directory.path))
          .toSet();
      expect(files, {
        'theme.json',
        'frames/photo_frame_horizontal_01.png',
        'frames/photo_frame_vertical_01.png',
        'frames/photo_frame_horizontal_01.json',
        'frames/photo_frame_vertical_01.json',
        'instructions.png',
        'sounds/timer.m4a',
        'sounds/shutter.m4a',
      });

      // The copy loads cleanly: same frames and layouts as built-in.
      final theme = await lib.load(pack.id);
      expect(theme.name, 'Wedding 2027!');
      expect(
        theme.palette,
        AppPalette.fromBase(
          red: AppPalette.christmas.red,
          gold: AppPalette.christmas.gold,
          background: AppPalette.christmas.background,
        ),
      );
      expect(theme.art.start, isNull, reason: 'no START art built in');
      expect(theme.art.instructions, isA<FileImage>());
      expect(theme.warnings, isEmpty);
      final layouts = theme.catalog.templates.map((t) => t.layout).toList();
      expect(layouts.map((l) => l.slots), [
        FrameLayout.grid2x2.slots,
        FrameLayout.strip2x4.slots,
      ]);
      expect(layouts.map((l) => l.previewFull), [false, false]);
    });
  });
}
