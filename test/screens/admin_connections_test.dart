import 'dart:convert';
import 'dart:io';

import 'package:flutter_photobooth/screens/admin_connections.dart';
import 'package:flutter_photobooth/services/settings_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory dir;
  late File file;
  late SettingsService settings;
  late List<String> errors;
  late List<String> tested;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('connections_');
    file = File(p.join(dir.path, 'settings.json'));
    errors = [];
    tested = [];
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Future<void> pumpCard(
    WidgetTester tester, {
    String? printerError,
    bool cameraOk = true,
  }) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    settings = SettingsService(file, defaultPin: '123456');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ConnectionSettings(
              settings: settings,
              // The admin screen's wrapper: errors show at the top.
              run: (what, action) async {
                try {
                  await action();
                } catch (e) {
                  errors.add(e is StateError ? e.message : '$e');
                }
              },
              testCamera: (server) async {
                tested.add(server);
                return cameraOk
                    ? (reached: true, ok: true, camera: 'Sony', error: null)
                    : (
                        reached: true,
                        ok: false,
                        camera: null,
                        error: 'No camera found',
                      );
              },
              testPrinter: (server) async {
                tested.add(server);
                return printerError;
              },
              testDrive: (server, key) async {
                tested.add('$server $key');
                return key == 'right' ? null : 'refused';
              },
            ),
          ),
        ),
      ),
    );
  }

  Future<Map<String, dynamic>> saved(WidgetTester tester) async {
    for (var i = 0; i < 100 && !file.existsSync(); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
    }
    await tester.pump();
    return jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
  }

  testWidgets('camera server: switch on and a new address are saved', (
    tester,
  ) async {
    await pumpCard(tester);
    await tester.enterText(
      find.byKey(const Key('capture-address')),
      'http://mac.local:8767',
    );
    await tester.tap(find.byKey(const Key('capture-switch')));
    expect((await saved(tester))['capture'], {
      'on': true,
      'server': 'http://mac.local:8767',
    });
    expect(
      tester
          .widget<SwitchListTile>(find.byKey(const Key('capture-switch')))
          .value,
      isTrue,
    );
  });

  testWidgets('a bad address is refused with a hint', (tester) async {
    await pumpCard(tester);
    await tester.enterText(find.byKey(const Key('print-address')), 'mac');
    await tester.tap(find.byKey(const Key('print-save')));
    await tester.pump();
    expect(errors, [ConnectionSettings.addressHint]);
    expect(file.existsSync(), isFalse);
  });

  testWidgets('printer mode and address are saved', (tester) async {
    await pumpCard(tester);
    await tester.enterText(
      find.byKey(const Key('print-address')),
      'http://10.0.0.5:8765',
    );
    await tester.tap(find.text('Print server'));
    expect((await saved(tester))['printer'], {
      'mode': 'network',
      'server': 'http://10.0.0.5:8765',
    });
  });

  testWidgets('Drive: switch on saves the address and key; Test sends both', (
    tester,
  ) async {
    await pumpCard(tester);
    await tester.enterText(
      find.byKey(const Key('drive-address')),
      'https://drive.example.com',
    );
    await tester.enterText(find.byKey(const Key('drive-key')), 'right');
    await tester.ensureVisible(find.byKey(const Key('drive-test')));
    await tester.tap(find.byKey(const Key('drive-test')));
    await tester.pump();
    expect(tested, ['https://drive.example.com right']);
    expect(
      find.text('Drive server reachable; API key accepted'),
      findsOneWidget,
    );

    await tester.ensureVisible(find.byKey(const Key('drive-switch')));
    await tester.tap(find.byKey(const Key('drive-switch')));
    expect((await saved(tester))['drive'], {
      'on': true,
      'server': 'https://drive.example.com',
      'apiKey': 'right',
    });
  });

  testWidgets('Drive on without an address is refused', (tester) async {
    await pumpCard(tester);
    await tester.ensureVisible(find.byKey(const Key('drive-switch')));
    await tester.tap(find.byKey(const Key('drive-switch')));
    await tester.pump();
    expect(errors, [ConnectionSettings.addressHint]);
  });

  testWidgets('Test shows what each server said', (tester) async {
    await pumpCard(tester, cameraOk: false, printerError: 'Not reachable');
    await tester.tap(find.byKey(const Key('capture-test')));
    await tester.tap(find.byKey(const Key('print-test')));
    await tester.pump();
    expect(tested, [settings.captureServer, settings.printServer]);
    expect(
      find.text('The camera server answered, but: No camera found'),
      findsOneWidget,
    );
    expect(find.text('Not reachable'), findsOneWidget);
    expect(file.existsSync(), isFalse, reason: 'testing saves nothing');
  });
}
