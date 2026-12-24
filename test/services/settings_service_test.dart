import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_photobooth/services/settings_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory dir;
  late File file;
  late DateTime now;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('settings_');
    file = File(p.join(dir.path, SettingsService.fileName));
    now = DateTime(2026, 12, 9, 10);
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Future<SettingsService> settings({String defaultPin = '123456'}) async {
    final s = SettingsService(
      file,
      defaultPin: defaultPin,
      clock: () => now,
      random: Random(1),
    );
    await s.load();
    return s;
  }

  group('colour looks switch (step 27)', () {
    test('default comes from the build setting', () async {
      expect((await settings()).filtersEnabled, isTrue);
      final off = SettingsService(
        file,
        defaultPin: '123456',
        defaultFilters: false,
      );
      await off.load();
      expect(off.filtersEnabled, isFalse);
    });

    test('saved, read back, and other keys kept', () async {
      await (await settings()).setActiveTheme('wedding');
      await (await settings()).setFiltersEnabled(false);
      final s = await settings();
      expect(s.filtersEnabled, isFalse);
      expect(s.activeTheme, 'wedding');
      expect(jsonDecode(file.readAsStringSync())['filters'], false);

      await s.setFiltersEnabled(true);
      expect((await settings()).filtersEnabled, isTrue);
    });

    test('a non-bool value gives the default', () async {
      file.writeAsStringSync('{"filters": "no"}');
      expect((await settings()).filtersEnabled, isTrue);
    });
  });

  group('hand gestures + auto countdown switches', () {
    test('defaults come from the build settings', () async {
      final s = await settings();
      expect(s.gesturesEnabled, isTrue);
      expect(s.autoCountdown, isTrue);
      final off = SettingsService(
        file,
        defaultPin: '123456',
        defaultGestures: false,
        defaultAutoCountdown: false,
      );
      await off.load();
      expect(off.gesturesEnabled, isFalse);
      expect(off.autoCountdown, isFalse);
    });

    test('saved and read back; other keys kept', () async {
      await (await settings()).setFiltersEnabled(false);
      await (await settings()).setGesturesEnabled(false);
      await (await settings()).setAutoCountdown(false);
      final s = await settings();
      expect(s.gesturesEnabled, isFalse);
      expect(s.autoCountdown, isFalse);
      expect(s.filtersEnabled, isFalse);
      final saved = jsonDecode(file.readAsStringSync());
      expect(saved['gestures'], false);
      expect(saved['autoCountdown'], false);
    });

    test('non-bool values give the defaults', () async {
      file.writeAsStringSync('{"gestures": "no", "autoCountdown": 0}');
      final s = await settings();
      expect(s.gesturesEnabled, isTrue);
      expect(s.autoCountdown, isTrue);
    });
  });

  group('connections', () {
    test('defaults come from the build settings', () async {
      final d = await settings();
      expect(d.captureOn, isFalse);
      expect(d.captureServer, 'http://photobooth-mac.local:8767');
      expect(d.printerMode, PrinterMode.mock);
      expect(d.printServer, 'http://localhost:8765');
      final built = SettingsService(
        file,
        defaultPin: '123456',
        defaultCapture: true,
        defaultCaptureServer: 'http://mac.local:9000',
        defaultPrinterMode: PrinterMode.network,
        defaultPrintServer: 'http://192.168.1.50:8765',
      );
      await built.load();
      expect(built.captureOn, isTrue);
      expect(built.captureServer, 'http://mac.local:9000');
      expect(built.printerMode, PrinterMode.network);
      expect(built.printServer, 'http://192.168.1.50:8765');
    });

    test('saved and read back; other keys kept', () async {
      await (await settings()).setFiltersEnabled(false);
      await (await settings()).setCapture(
        on: true,
        server: ' http://mac.local:8767 ',
      );
      await (await settings()).setPrinter(
        mode: PrinterMode.network,
        server: 'http://10.0.0.5:8765',
      );
      final s = await settings();
      expect(s.captureOn, isTrue);
      expect(s.captureServer, 'http://mac.local:8767');
      expect(s.printerMode, PrinterMode.network);
      expect(s.printServer, 'http://10.0.0.5:8765');
      expect(s.filtersEnabled, isFalse);
      final saved = jsonDecode(file.readAsStringSync());
      expect(saved['capture'], {'on': true, 'server': 'http://mac.local:8767'});
      expect(saved['printer'], {
        'mode': 'network',
        'server': 'http://10.0.0.5:8765',
      });
    });

    test(
      'a bad address is refused, and bad saved values give defaults',
      () async {
        final s = await settings();
        for (final bad in ['', 'mac.local:8767', 'ftp://mac', 'http://']) {
          expect(SettingsService.isValidAddress(bad), isFalse, reason: bad);
          expect(
            () => s.setCapture(on: true, server: bad),
            throwsArgumentError,
            reason: bad,
          );
        }
        file.writeAsStringSync(
          '{"capture": {"on": "yes", "server": "nope"}, '
          '"printer": {"mode": "laser", "server": 5}}',
        );
        final d = await settings();
        expect(d.captureOn, isFalse);
        expect(d.captureServer, 'http://photobooth-mac.local:8767');
        expect(d.printerMode, PrinterMode.mock);
        expect(d.printServer, 'http://localhost:8765');
      },
    );
  });

  group('drive', () {
    test('off without a server; on when one is built in', () async {
      final d = await settings();
      expect((d.driveOn, d.driveServer, d.driveApiKey), (false, '', ''));
      final built = SettingsService(
        file,
        defaultPin: '123456',
        defaultDriveServer: 'https://drive.example.com',
        defaultDriveApiKey: 'k1',
      );
      await built.load();
      expect(built.driveOn, isTrue);
      expect(built.driveServer, 'https://drive.example.com');
      expect(built.driveApiKey, 'k1');
    });

    test('saved and read back; off may keep an empty address', () async {
      await (await settings()).setDrive(
        on: true,
        server: 'https://drive.example.com',
        apiKey: ' k2 ',
      );
      var s = await settings();
      expect(
        (s.driveOn, s.driveServer, s.driveApiKey),
        (true, 'https://drive.example.com', 'k2'),
      );
      await s.setDrive(on: false, server: '', apiKey: '');
      s = await settings();
      expect((s.driveOn, s.driveServer), (false, ''));
      expect(
        () => s.setDrive(on: true, server: '', apiKey: ''),
        throwsArgumentError,
      );
    });
  });

  group('theme', () {
    test('none saved = built-in', () async {
      expect((await settings()).activeTheme, isNull);
    });

    test('saved and read back after a restart', () async {
      await (await settings()).setActiveTheme('wedding');
      expect((await settings()).activeTheme, 'wedding');

      await (await settings()).setActiveTheme(null);
      expect((await settings()).activeTheme, isNull);
    });

    test('a broken or odd file gives the defaults', () async {
      for (final text in ['{"theme": ', '[1, 2]', '{"theme": 7}', '']) {
        file.writeAsStringSync(text);
        final s = await settings();
        expect(s.activeTheme, isNull, reason: text);
        expect(s.checkPin('123456'), isA<PinAccepted>(), reason: text);
      }
    });

    test('unknown keys are kept; no temp file left behind', () async {
      file.writeAsStringSync(jsonEncode({'future': 'x'}));
      await (await settings()).setActiveTheme('a');
      final data = jsonDecode(file.readAsStringSync());
      expect(data, {'future': 'x', 'theme': 'a'});
      expect(File('${file.path}.tmp').existsSync(), isFalse);
    });
  });

  group('PIN', () {
    test('the build-time PIN works until one is saved', () async {
      final s = await settings();
      expect(s.usingDefaultPin, isTrue);
      expect(s.checkPin('123456'), isA<PinAccepted>());
      expect(s.checkPin('654321'), isA<PinRejected>());
    });

    test('an invalid build-time PIN falls back to 000000', () async {
      for (final bad in ['', '1234', '12345a', '1234567']) {
        final s = await settings(defaultPin: bad);
        expect(s.checkPin('000000'), isA<PinAccepted>(), reason: bad);
      }
    });

    test('a changed PIN is saved hashed and survives a restart', () async {
      final s = await settings();
      await s.changePin('246810');
      expect(s.usingDefaultPin, isFalse);
      expect(s.checkPin('246810'), isA<PinAccepted>());
      expect(s.checkPin('123456'), isA<PinRejected>(), reason: 'old PIN');

      final text = file.readAsStringSync();
      expect(text, isNot(contains('246810')));
      final restarted = await settings();
      expect(restarted.checkPin('246810'), isA<PinAccepted>());
    });

    test('changePin refuses anything but 6 digits', () async {
      final s = await settings();
      for (final bad in ['12345', '1234567', 'abcdef', '12 456']) {
        expect(() => s.changePin(bad), throwsArgumentError, reason: bad);
      }
      expect(s.usingDefaultPin, isTrue);
    });

    test('non-digit input never matches', () async {
      final s = await settings();
      expect(s.checkPin('12345'), isA<PinRejected>());
      expect(s.checkPin(''), isA<PinRejected>());
    });

    test('5 wrong in a row lock it for 60 s', () async {
      final s = await settings();
      final left = [
        for (var i = 0; i < 4; i++)
          (s.checkPin('000000') as PinRejected).triesLeft,
      ];
      expect(left, [4, 3, 2, 1]);

      final locked = s.checkPin('000000');
      expect(locked, isA<PinLocked>());
      expect((locked as PinLocked).remaining, SettingsService.lockout);

      // Even the right PIN is refused while locked.
      now = now.add(const Duration(seconds: 59));
      expect(s.checkPin('123456'), isA<PinLocked>());
      expect(s.lockedFor, const Duration(seconds: 1));

      now = now.add(const Duration(seconds: 1));
      expect(s.lockedFor, isNull);
      expect(s.checkPin('123456'), isA<PinAccepted>());
    });

    test('a right PIN resets the count', () async {
      final s = await settings();
      for (var i = 0; i < 4; i++) {
        s.checkPin('000000');
      }
      expect(s.checkPin('123456'), isA<PinAccepted>());
      expect((s.checkPin('000000') as PinRejected).triesLeft, 4);
    });
  });
}
