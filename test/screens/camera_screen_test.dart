import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_photobooth/screens/camera_screen.dart';
import 'package:flutter_photobooth/services/camera/camera_service.dart';
import 'package:flutter_photobooth/services/gesture_service.dart';
import 'package:flutter_photobooth/services/sound_service.dart';
import 'package:flutter_photobooth/widgets/badge_label.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Instant camera; [failNext] makes the next capture throw.
class TestCamera extends CameraService {
  TestCamera() : super(warmUp: Duration.zero);

  int shots = 0;
  bool failNext = false;

  @override
  Future<void> openDevice() async =>
      reportChoice(const [CameraDevice(name: 'Test Cam')], 0);

  @override
  Future<void> closeDevice() async {}

  @override
  Future<CapturedPhoto> takePicture() async {
    if (failNext) {
      failNext = false;
      throw Exception('sensor glitch');
    }
    shots++;
    return CapturedPhoto(Uint8List.fromList([shots]), extension: 'jpg');
  }

  @override
  Widget buildPreview(BuildContext context) => const SizedBox.expand();
}

class LogEffect implements SoundEffect {
  LogEffect(this.log);
  final List<String> log;
  String name = '';

  @override
  Future<void> load(String asset) async => name = asset.split('/').last;
  @override
  Future<void> play() async => log.add('$name play');
  @override
  Future<void> stop() async => log.add('$name stop');
  @override
  Future<void> setVolume(double v) async {}
  @override
  Future<void> dispose() async {}
}

void main() {
  late TestCamera camera;
  late SoundService sounds;
  late List<String> soundLog;
  late List<int> saved;
  late int done;
  late int backs;

  /// Starts the camera. Its warm-up is a timer, and widget-test timers only
  /// advance when pumped — awaiting start() without pumping hangs forever.
  /// The warm-up timer is only created once openDevice() completes, so keep
  /// pumping until start() has finished (never `await` it un-pumped).
  Future<void> startCamera(WidgetTester tester) async {
    var started = false;
    camera.start().then((_) => started = true);
    for (var i = 0; i < 20 && !started; i++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
    expect(started, isTrue, reason: 'camera.start() did not finish');
  }

  Future<void> pumpScreen(
    WidgetTester tester, {
    bool start = true,
    Stream<PalmEvent>? palms,
    bool autoStart = true,
    bool showCaptureButton = true,
    void Function()? onRearm,
    int? timerSoundAt,
    int? gestureCountdown,
    Future<CapturedPhoto> Function()? takePhoto,
    bool flashFirst = false,
  }) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    camera = TestCamera();
    soundLog = [];
    sounds = SoundService(createEffect: () => LogEffect(soundLog));
    await sounds.load();
    saved = [];
    done = 0;
    backs = 0;
    if (start) await startCamera(tester);

    await tester.pumpWidget(
      MaterialApp(
        home: CameraScreen(
          camera: camera,
          sounds: sounds,
          onPhoto: (photo) async => saved.add(photo.bytes.first),
          onBack: () => backs++,
          onDone: () => done++,
          palms: palms == null ? null : PalmWatch(palms, rearm: onRearm),
          autoStart: autoStart,
          showCaptureButton: showCaptureButton,
          timerSoundAt: timerSoundAt ?? 3,
          gestureCountdown: gestureCountdown ?? 2,
          takePhoto: takePhoto,
          flashFirst: flashFirst,
        ),
      ),
    );
  }

  Future<void> seconds(WidgetTester tester, double s) =>
      tester.pump(Duration(milliseconds: (s * 1000).round()));

  /// Let a capture finish (flash + 300 ms hold).
  Future<void> settleCapture(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('Back and Capture are as tall as the plain photo counter', (
    tester,
  ) async {
    await pumpScreen(tester);
    final counter = tester.getRect(
      find
          .ancestor(
            of: find.text('Photos: 0 / 4'),
            matching: find.byType(DecoratedBox),
          )
          .first,
    );
    expect(counter.height, BadgeLabel.counterHeight);
    for (final label in ['Back', 'Capture']) {
      final button = tester.renderObject<RenderBox>(
        find.ancestor(of: find.text(label), matching: find.byType(TextButton)),
      );
      expect(button.size.height, BadgeLabel.counterHeight, reason: label);
    }
    Rect rect(String label) => tester.getRect(
      find.ancestor(of: find.text(label), matching: find.byType(TextButton)),
    );
    expect(rect('Back').left, closeTo(30, 0.5), reason: 'at the left edge');
    expect(rect('Capture').right, closeTo(1890, 0.5), reason: 'right edge');
  });

  testWidgets('full flow: 10 s each ×4 → 4 photos → onDone', (tester) async {
    await pumpScreen(tester);
    expect(find.text('10'), findsOneWidget);
    expect(find.text('Photos: 0 / 4'), findsOneWidget);

    await seconds(tester, 10);
    await settleCapture(tester);
    expect(saved, [1]);
    expect(find.text('Photos: 1 / 4'), findsOneWidget);
    expect(find.text('10'), findsOneWidget, reason: 'next countdown is 10 s');

    for (var i = 0; i < 3; i++) {
      await seconds(tester, 10);
      await settleCapture(tester);
    }
    expect(saved, [1, 2, 3, 4]);
    expect(done, 1);
    expect(camera.shots, 4);
  });

  testWidgets('debug builds show which camera is in use', (tester) async {
    await pumpScreen(tester);
    final caption = find.byKey(const Key('camera-name'));
    expect(caption, findsOneWidget);
    expect(
      find.descendant(of: caption, matching: find.text('Test Cam')),
      findsOneWidget,
    );
  });

  testWidgets('flashFirst: shutter at the request, "Saving" until the photo '
      'arrives, then the next countdown', (tester) async {
    var photo = Completer<CapturedPhoto>();
    await pumpScreen(tester, takePhoto: () => photo.future, flashFirst: true);
    await seconds(tester, 10);
    await tester.pump();
    expect(soundLog, contains('shutter.m4a play'), reason: 'at the request');
    expect(find.text(CameraScreen.savingNotice), findsOneWidget);
    expect(saved, isEmpty);
    await tester.tap(find.text('Capture'));
    await seconds(tester, 3);
    expect(saved, isEmpty, reason: 'no second photo while waiting');

    photo.complete(CapturedPhoto(Uint8List.fromList([7]), extension: 'jpg'));
    photo = Completer<CapturedPhoto>();
    await settleCapture(tester);
    expect(saved, [7]);
    expect(find.text(CameraScreen.savingNotice), findsNothing);
    expect(find.text('Photos: 1 / 4'), findsOneWidget);
    expect(find.text('10'), findsOneWidget, reason: 'next countdown');
  });

  testWidgets('timer sound at 3 s left; shutter on capture', (tester) async {
    await pumpScreen(tester);
    await seconds(tester, 6); // ticks 10…4
    expect(soundLog, isEmpty);
    await seconds(tester, 1); // tick 3
    expect(soundLog, ['timer.m4a play']);

    await seconds(tester, 3);
    await settleCapture(tester);
    expect(soundLog, contains('shutter.m4a play'));
  });

  testWidgets('no countdown until the camera is ready', (tester) async {
    await pumpScreen(tester, start: false);
    expect(find.text('Starting camera…'), findsOneWidget);
    expect(find.byType(BadgeLabel), findsOneWidget, reason: 'counter only');

    await startCamera(tester);
    await tester.pump();
    expect(find.text('10'), findsOneWidget);
    expect(find.text('Starting camera…'), findsNothing);
  });

  testWidgets('failed capture → message and retry after 10 s', (tester) async {
    await pumpScreen(tester);
    camera.failNext = true;
    await seconds(tester, 10);
    await tester.pump();
    expect(find.textContaining("let's try that again"), findsOneWidget);
    expect(saved, isEmpty);
    expect(find.text('10'), findsOneWidget);

    await seconds(tester, 10);
    await settleCapture(tester);
    expect(saved, [1]);
    expect(find.textContaining("let's try"), findsNothing);
  });

  testWidgets('failed save → message and retry', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    camera = TestCamera();
    await startCamera(tester);
    var attempts = 0;
    sounds = SoundService(createEffect: () => LogEffect([]));
    await tester.pumpWidget(
      MaterialApp(
        home: CameraScreen(
          camera: camera,
          sounds: sounds,
          onPhoto: (_) async {
            if (attempts++ == 0) throw Exception('disk full');
          },
          onBack: () {},
          onDone: () {},
        ),
      ),
    );
    await seconds(tester, 10);
    await tester.pump();
    expect(find.textContaining("Couldn't save"), findsOneWidget);
    expect(find.text('Photos: 0 / 4'), findsOneWidget);

    await seconds(tester, 10);
    await settleCapture(tester);
    expect(find.text('Photos: 1 / 4'), findsOneWidget);
  });

  testWidgets('Capture button shoots now and restarts the countdown', (
    tester,
  ) async {
    await pumpScreen(tester);
    await seconds(tester, 2);
    await tester.tap(find.text('Capture'));
    await settleCapture(tester);
    expect(saved, [1]);
    expect(find.text('10'), findsOneWidget);

    // The cancelled first countdown must not fire an extra capture.
    await seconds(tester, 9);
    expect(saved, [1]);
    await seconds(tester, 1);
    await settleCapture(tester);
    expect(saved, [1, 2]);
  });

  testWidgets('camera error stops the countdown and explains', (tester) async {
    await pumpScreen(tester);
    await seconds(tester, 3);
    // ignore: invalid_use_of_protected_member
    camera.reportError('webcam unplugged');
    await tester.pump();
    expect(find.textContaining('Camera problem'), findsOneWidget);

    await seconds(tester, 20);
    expect(saved, isEmpty);
  });

  testWidgets('Back stops everything and calls onBack', (tester) async {
    await pumpScreen(tester);
    await seconds(tester, 3);
    await tester.tap(find.text('Back'));
    await seconds(tester, 20);
    expect(backs, 1);
    expect(saved, isEmpty);
  });

  group('hand gestures', () {
    late StreamController<PalmEvent> palms;
    setUp(() => palms = StreamController<PalmEvent>.broadcast());
    tearDown(() => palms.close());

    /// Stream events arrive in a microtask; the second pump builds the
    /// frame they changed.
    Future<void> send(WidgetTester tester, PalmEvent event) async {
      palms.add(event);
      await tester.pump();
      await tester.pump();
    }

    Future<void> palm(WidgetTester tester) =>
        send(tester, const PalmTriggered());

    int bells() => soundLog.where((l) => l == 'timer.m4a play').length;

    testWidgets(
      'a palm cuts the 10 s countdown to 2 s and plays the sound once',
      (tester) async {
        await pumpScreen(tester, palms: palms.stream);
        await seconds(tester, 2); // 8 left
        expect(find.text('8'), findsOneWidget);

        await palm(tester);
        expect(find.text('2'), findsOneWidget);
        expect(bells(), 1, reason: 'a 2 s countdown never reaches tick 3');

        await seconds(tester, 2);
        await settleCapture(tester);
        expect(saved, [1]);
        expect(find.text('10'), findsOneWidget, reason: 'auto-start goes on');
        expect(bells(), 1);
      },
    );

    testWidgets('a sound already playing is not restarted', (tester) async {
      await pumpScreen(tester, palms: palms.stream, timerSoundAt: 5);
      await seconds(tester, 6); // 4 left; the sound started at 5
      expect(bells(), 1);
      await palm(tester);
      expect(find.text('2'), findsOneWidget);
      expect(bells(), 1);
    });

    testWidgets('a palm countdown that reaches the sound plays it once', (
      tester,
    ) async {
      await pumpScreen(
        tester,
        palms: palms.stream,
        timerSoundAt: 3,
        gestureCountdown: 3,
      );
      await seconds(tester, 2); // 8 left
      await palm(tester);
      expect(find.text('3'), findsOneWidget);
      expect(bells(), 1, reason: 'from the tick, not also from the palm');
    });

    testWidgets('at 2 s or less a palm changes nothing', (tester) async {
      await pumpScreen(tester, palms: palms.stream);
      await seconds(tester, 8); // 2 left
      await palm(tester);
      expect(find.text('2'), findsOneWidget);
      await seconds(tester, 1);
      expect(find.text('1'), findsOneWidget, reason: 'not restarted');
    });

    testWidgets('autoStart off: waits with a hint; a palm starts 2 s', (
      tester,
    ) async {
      await pumpScreen(tester, palms: palms.stream, autoStart: false);
      await seconds(tester, 15);
      expect(saved, isEmpty, reason: 'no countdown by itself');
      expect(find.textContaining('open hand'), findsOneWidget);
      expect(find.byType(BadgeLabel), findsOneWidget, reason: 'counter only');

      await palm(tester);
      expect(find.text('2'), findsOneWidget);
      expect(find.textContaining('open hand'), findsNothing);
      await seconds(tester, 2);
      await settleCapture(tester);
      expect(saved, [1]);

      await seconds(tester, 10);
      expect(saved, [1], reason: 'waits again for the next photo');
      expect(find.textContaining('open hand'), findsOneWidget);
      for (var i = 0; i < 3; i++) {
        await palm(tester);
        await seconds(tester, 2);
        await settleCapture(tester);
      }
      expect(saved, [1, 2, 3, 4]);
      expect(done, 1);
    });

    testWidgets('re-armed at every new countdown (auto mode)', (tester) async {
      var rearms = 0;
      await pumpScreen(tester, palms: palms.stream, onRearm: () => rearms++);
      expect(rearms, 1, reason: 'first countdown');
      for (var i = 0; i < 3; i++) {
        await seconds(tester, 10);
        await settleCapture(tester);
      }
      expect(saved, [1, 2, 3]);
      expect(rearms, 4, reason: 'one per countdown');
    });

    testWidgets('re-armed while waiting for the next palm (autoStart off)', (
      tester,
    ) async {
      var rearms = 0;
      await pumpScreen(
        tester,
        palms: palms.stream,
        autoStart: false,
        onRearm: () => rearms++,
      );
      await palm(tester);
      await seconds(tester, 2);
      await settleCapture(tester);
      expect(saved, [1]);
      expect(rearms, 1, reason: 'after the photo, waiting again');
    });

    testWidgets('autoStart off without palms: waits for Capture', (
      tester,
    ) async {
      await pumpScreen(tester, autoStart: false);
      expect(find.text('10'), findsNothing, reason: 'nothing counts down');
      expect(find.text('Tap Capture to take a photo'), findsOneWidget);

      await tester.tap(find.text('Capture'));
      await settleCapture(tester);
      expect(saved, [1]);
      expect(
        find.text('Tap Capture to take a photo'),
        findsOneWidget,
        reason: 'waits again for the next photo',
      );
    });

    testWidgets('no palms and no Capture button: counts down anyway', (
      tester,
    ) async {
      await pumpScreen(tester, autoStart: false, showCaptureButton: false);
      expect(find.text('10'), findsOneWidget);
    });

    testWidgets('a palm while capturing is ignored', (tester) async {
      await pumpScreen(tester, palms: palms.stream);
      await seconds(tester, 10); // capture starts
      await palm(tester);
      await settleCapture(tester);
      expect(saved, [1]);
      expect(find.text('10'), findsOneWidget, reason: 'normal next countdown');
    });

    testWidgets('a palm before the camera is ready is ignored', (tester) async {
      await pumpScreen(
        tester,
        start: false,
        palms: palms.stream,
        autoStart: false,
      );
      await palm(tester);
      expect(find.text('2'), findsNothing);
    });

    testWidgets('the ring shows while a palm is held, hides at 0', (
      tester,
    ) async {
      await pumpScreen(tester, palms: palms.stream);
      expect(find.byKey(const Key('palm-ring')), findsNothing);
      await send(tester, const PalmProgress(0.5));
      expect(find.byKey(const Key('palm-ring')), findsOneWidget);
      final ring = tester.widget<CircularProgressIndicator>(
        find.byType(CircularProgressIndicator),
      );
      expect(ring.value, 0.5);
      await send(tester, const PalmProgress(0));
      expect(find.byKey(const Key('palm-ring')), findsNothing);
    });

    testWidgets('leaving the screen cancels the palm subscription', (
      tester,
    ) async {
      var cancelled = false;
      final source = StreamController<PalmEvent>(
        onCancel: () => cancelled = true,
      );
      await pumpScreen(tester, palms: source.stream);
      expect(source.hasListener, isTrue);
      await tester.pumpWidget(const SizedBox());
      expect(cancelled, isTrue);
    });
  });
}
