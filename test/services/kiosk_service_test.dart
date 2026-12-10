import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_photobooth/services/kiosk_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  late List<String> calls;
  late List<bool> awake;

  KioskService kiosk(TargetPlatform platform, {bool channelFails = false}) {
    calls = [];
    awake = [];
    messenger.setMockMethodCallHandler(KioskService.defaultChannel, (
      call,
    ) async {
      calls.add('${call.method}(${call.arguments})');
      if (channelFails) throw PlatformException(code: 'boom');
      return call.method == 'openFolder' ? true : null;
    });
    return KioskService(
      platform: platform,
      setAwake: (on) async => awake.add(on),
    );
  }

  tearDown(
    () => messenger.setMockMethodCallHandler(KioskService.defaultChannel, null),
  );

  for (final platform in [TargetPlatform.macOS, TargetPlatform.windows]) {
    test('$platform: enter = awake + full screen + hidden pointer; exit '
        'reverses', () async {
      final k = kiosk(platform);
      await k.enter();
      expect(calls, ['setFullScreen(true)', 'setCursorHidden(true)']);
      expect(awake, [true]);

      calls.clear();
      await k.exit();
      expect(calls, ['setFullScreen(false)', 'setCursorHidden(false)']);
      expect(awake.last, isFalse);
    });
  }

  test('iOS: awake, no window channel call (uses SystemChrome)', () async {
    final k = kiosk(TargetPlatform.iOS);
    await k.enter();
    expect(awake, [true]);
    expect(calls, isEmpty);
  });

  test('channel failure is swallowed (never stops the booth)', () async {
    final k = kiosk(TargetPlatform.windows, channelFails: true);
    await expectLater(k.enter(), completes);
    expect(awake, [true]);
  });

  test('wakelock failure is swallowed too', () async {
    final k = KioskService(
      platform: TargetPlatform.macOS,
      setAwake: (_) async => throw Exception('no wakelock'),
    );
    messenger.setMockMethodCallHandler(
      KioskService.defaultChannel,
      (_) async => null,
    );
    await expectLater(k.enter(), completes);
  });

  test('kiosk is off in debug/test builds by default', () {
    expect(KioskService.enabledByDefault, kReleaseMode);
  });

  test('openFolder + pointer on desktop (admin screen)', () async {
    final k = kiosk(TargetPlatform.macOS);
    expect(k.canOpenFolders, isTrue);
    expect(await k.openFolder(Directory('/tmp/themes')), isTrue);
    await k.setPointerVisible(true);
    await k.setPointerVisible(false);
    expect(calls, [
      'openFolder(/tmp/themes)',
      'setCursorHidden(false)',
      'setCursorHidden(true)',
    ]);
  });

  test('openFolder: not on iPad; a failure is false', () async {
    final ipad = kiosk(TargetPlatform.iOS);
    expect(ipad.canOpenFolders, isFalse);
    expect(await ipad.openFolder(Directory('/x')), isFalse);
    await ipad.setPointerVisible(true);
    expect(calls, isEmpty);

    final failing = kiosk(TargetPlatform.windows, channelFails: true);
    expect(await failing.openFolder(Directory('/x')), isFalse);
  });
}
