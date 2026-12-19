// Hand-gesture wiring in the app shell (step 23e): the GESTURE /
// AUTO_COUNTDOWN flags and the camera-screen hookup.
import 'dart:async';
import 'dart:io';

import 'package:flutter_photobooth/app.dart';
import 'package:flutter_photobooth/config/templates.dart';
import 'package:flutter_photobooth/services/camera/camera_service.dart';
import 'package:flutter_photobooth/services/composite_service.dart';
import 'package:flutter_photobooth/services/gesture_service.dart';
import 'package:flutter_photobooth/services/printer_service.dart';
import 'package:flutter_photobooth/services/session_service.dart';
import 'package:flutter_photobooth/services/settings_service.dart';
import 'package:flutter_photobooth/services/sound_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'screens/camera_screen_test.dart' show LogEffect;
import 'support/fake_camera.dart';

/// A fake camera that also "streams" frames (like macOS / iPad).
class StreamingCamera extends FakeCameraService {
  StreamingCamera() : super(warmUp: Duration.zero);

  int framesStarted = 0;
  int framesStopped = 0;

  @override
  bool get supportsFrames => true;

  @override
  Future<void> startFrames(void Function(PreviewFrame frame) onFrame) async =>
      framesStarted++;

  @override
  Future<void> stopFrames() async => framesStopped++;
}

/// Hands out a controllable palm stream and tracks its listener.
class FakeGestures implements GestureService {
  final palms$ = StreamController<PalmEvent>.broadcast();
  StreamSubscription<PreviewFrame>? frames;
  int disposed = 0;

  @override
  PalmWatch palms(Stream<PreviewFrame> frames) {
    late StreamController<PalmEvent> out;
    StreamSubscription<PalmEvent>? relay;
    out = StreamController<PalmEvent>(
      onListen: () {
        this.frames = frames.listen((_) {});
        relay = palms$.stream.listen(out.add);
      },
      onCancel: () {
        unawaited(relay?.cancel());
        final f = this.frames;
        this.frames = null;
        return f?.cancel();
      },
    );
    return PalmWatch(out.stream);
  }

  @override
  Future<void> dispose() async => disposed++;
}

void main() {
  group('createGestureService', () {
    test('defaults: gestures on, automatic countdown on', () {
      expect(gestureChoice, 'on');
      expect(autoCountdownChoice, 'on');
    });

    test('GESTURE=off → null, and no model is loaded', () async {
      var loads = 0;
      final service = await createGestureService(
        StreamingCamera(),
        choice: 'off',
        load: () async {
          loads++;
          return FakeGestures();
        },
      );
      expect(service, isNull);
      expect(loads, 0);
    });

    test('a camera without frames (Windows) → null', () async {
      var loads = 0;
      final service = await createGestureService(
        FakeCameraService(),
        load: () async {
          loads++;
          return FakeGestures();
        },
      );
      expect(service, isNull);
      expect(loads, 0);
    });

    test('models failing to load → null, not thrown', () async {
      final service = await createGestureService(
        StreamingCamera(),
        load: () => Future.error(Exception('no model')),
      );
      expect(service, isNull);
    });

    test('on + a streaming camera → the loaded service', () async {
      final gestures = FakeGestures();
      expect(
        await createGestureService(
          StreamingCamera(),
          load: () async => gestures,
        ),
        same(gestures),
      );
    });
  });

  group('app shell', () {
    late Directory root;
    late StreamingCamera camera;
    late FakeGestures gestures;

    setUp(() async {
      root = await Directory.systemTemp.createTemp('gestures_app_');
    });
    tearDown(() => root.delete(recursive: true));

    Future<void> pumpApp(
      WidgetTester tester, {
      bool autoCountdown = true,
      SettingsService? settings,
    }) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final sounds = SoundService(createEffect: () => LogEffect([]));
      await sounds.load();
      camera = StreamingCamera();
      gestures = FakeGestures();
      await tester.pumpWidget(
        PhotoboothApp(
          camera: camera,
          session: SessionService(root: root),
          sounds: sounds,
          catalog: TemplateCatalog([]),
          composer: CompositeService(),
          printer: MockPrinterService(),
          gifs: null,
          gestures: gestures,
          autoCountdown: autoCountdown,
          settings: settings,
        ),
      );
      await tester.pump(const Duration(milliseconds: 50)); // camera ready
    }

    /// START creates the session folder: several real file-IO steps, each
    /// needing real time (runAsync) and then a pump to continue.
    Future<void> tapStart(WidgetTester tester) async {
      await tester.tap(find.text('START'));
      for (var i = 0; i < 20 && find.text('Back').evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
      await tester.pump();
    }

    testWidgets('the camera screen streams frames only while open', (
      tester,
    ) async {
      await pumpApp(tester);
      expect(gestures.frames, isNull, reason: 'no frames on the title');

      await tapStart(tester);
      expect(find.text('Back'), findsOneWidget, reason: 'camera screen');
      expect(gestures.frames, isNotNull);
      await tester.pump();
      expect(camera.framesStarted, 1);

      await tester.tap(find.text('Back'));
      await tester.pump();
      await tester.pump();
      expect(find.text('START'), findsOneWidget, reason: 'back on the title');
      expect(gestures.frames, isNull, reason: 'cancelled on leaving');
      expect(camera.framesStopped, 1);
    });

    testWidgets('AUTO_COUNTDOWN=off: waits for a palm, then counts 3 s', (
      tester,
    ) async {
      await pumpApp(tester, autoCountdown: false);
      await tapStart(tester);
      expect(find.textContaining('open hand'), findsOneWidget);
      expect(find.text('10'), findsNothing);

      gestures.palms$.add(const PalmTriggered());
      await tester.pump();
      await tester.pump();
      expect(find.text('3'), findsOneWidget);

      await tester.tap(find.text('Back'));
      await tester.pump();
    });

    SettingsService adminSettings({
      required bool gestures,
      required bool autoCountdown,
    }) => SettingsService(
      File('${root.path}/settings.json'),
      defaultPin: '123456',
      defaultGestures: gestures,
      defaultAutoCountdown: autoCountdown,
    );

    testWidgets('admin: gestures off → no frames, the countdown still runs', (
      tester,
    ) async {
      await pumpApp(
        tester,
        settings: adminSettings(gestures: false, autoCountdown: true),
      );
      await tapStart(tester);
      expect(gestures.frames, isNull, reason: 'gestures off: no frames');
      expect(camera.framesStarted, 0);
      expect(find.text('10'), findsOneWidget, reason: 'counting down');

      await tester.tap(find.text('Back'));
      await tester.pump();
    });

    testWidgets('admin: both off → the guest taps Capture', (tester) async {
      await pumpApp(
        tester,
        settings: adminSettings(gestures: false, autoCountdown: false),
      );
      await tapStart(tester);
      expect(find.text('Tap Capture to take a photo'), findsOneWidget);
      expect(find.text('10'), findsNothing, reason: 'nothing counts down');

      await tester.tap(find.text('Back'));
      await tester.pump();
    });

    testWidgets('closing the app disposes the gesture service', (tester) async {
      await pumpApp(tester);
      await tester.pumpWidget(const SizedBox());
      expect(gestures.disposed, 1);
    });
  });
}
