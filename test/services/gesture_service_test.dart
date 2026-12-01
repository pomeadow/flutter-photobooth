import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_photobooth/services/camera/camera_service.dart';
import 'package:flutter_photobooth/services/gesture_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hand_detection/hand_detection.dart';

Duration ms(int n) => Duration(milliseconds: n);

/// A hand [height] px tall in a 640×360 frame with [gesture].
Hand hand({
  GestureType gesture = GestureType.openPalm,
  double confidence = 0.9,
  double height = 120,
}) => Hand(
  boundingBox: BoundingBox.ltrb(100, 100, 200, 100 + height),
  score: 0.95,
  landmarks: const [],
  imageWidth: 640,
  imageHeight: 360,
  gesture: GestureResult(type: gesture, confidence: confidence),
);

final frame = PreviewFrame(
  width: 2,
  height: 1,
  bytesPerRow: 8,
  bytes: Uint8List(8),
);

void main() {
  group('PalmDebouncer (most checks: 65 % of the last 1 s, cooldown 2 s)', () {
    late PalmDebouncer d;
    setUp(() => d = PalmDebouncer());

    /// Feeds checks every [step] ms from [from], palm seen per [pattern]
    /// (repeated), until [to] (inclusive). Returns all events.
    List<PalmEvent> feed(
      String pattern, {
      int from = 0,
      required int to,
      int step = 167,
    }) {
      final events = <PalmEvent>[];
      var i = 0;
      for (var t = from; t <= to; t += step) {
        final palm = pattern[i++ % pattern.length] == 'y';
        events.addAll(d.observe(palm: palm, time: ms(t)));
      }
      return events;
    }

    int triggers(List<PalmEvent> e) => e.whereType<PalmTriggered>().length;
    List<double> progress(List<PalmEvent> e) => [
      for (final p in e.whereType<PalmProgress>()) p.value,
    ];

    test('a steady palm triggers after ~1 s, the ring rising first', () {
      final events = feed('y', to: 835); // 6 checks, 0.83 s
      expect(triggers(events), 0);
      final p = progress(events);
      expect(p, isNotEmpty);
      for (var i = 1; i < p.length; i++) {
        expect(p[i], greaterThan(p[i - 1]));
      }
      expect(triggers(feed('y', from: 1002, to: 1002)), 1);
    });

    test('4 of 6 checks (scattered misses) still triggers', () {
      final events = feed('yynyny', to: 2000);
      expect(triggers(events), 1);
    });

    test('a borderline palm (misses) never resets the ring to 0', () {
      final events = feed('yyny', to: 800);
      expect(progress(events).where((v) => v == 0), isEmpty);
    });

    test('a palm seen in under 2/3 of the checks never triggers', () {
      expect(triggers(feed('ynn', to: 5000)), 0);
      expect(triggers(feed('yyn', from: 5167, to: 5300)), 0, reason: 'short');
    });

    test('a quick wave does not trigger, and the ring goes back to 0', () {
      final events = feed('yy', to: 167) + feed('n', from: 334, to: 1500);
      expect(triggers(events), 0);
      expect(progress(events).last, 0);
    });

    test('a held palm triggers once', () {
      expect(triggers(feed('y', to: 6000)), 1);
    });

    test('after release it re-arms, but not before the cooldown', () {
      expect(triggers(feed('y', to: 1002)), 1); // trigger at ~1 s
      // Released for a whole window (1.17–2.17 s), back up at 2.3 s:
      feed('n', from: 1169, to: 2170);
      final early = feed('y', from: 2300, to: 2900);
      expect(triggers(early), 0, reason: 'cooling down until 3 s');
      expect(progress(early), isEmpty, reason: 'no ring while cooling');
      expect(triggers(feed('y', from: 3000, to: 4300)), 1); // hold from ~3.2 s
    });

    test('still held after the cooldown: no second trigger', () {
      expect(triggers(feed('y', to: 1002)), 1);
      expect(triggers(feed('y', from: 1169, to: 8000)), 0);
    });

    test('reset re-arms a held palm at once (no release, no cooldown)', () {
      expect(triggers(feed('y', to: 1002)), 1);
      d.reset();
      // Palm still up, no gap: triggers again after one more hold.
      expect(triggers(feed('y', from: 1169, to: 2200)), 1);
    });

    test('reset clears a hold in progress', () {
      feed('y', to: 668); // 0.67 s held
      d.reset();
      expect(triggers(feed('y', from: 835, to: 1500)), 0, reason: 'restarted');
      expect(triggers(feed('y', from: 1669, to: 1900)), 1);
    });

    test('custom tuning', () {
      final quick = PalmDebouncer(
        const GestureTuning(hold: Duration(milliseconds: 400), minShare: 0.5),
      );
      final events = <PalmEvent>[];
      for (var t = 0; t <= 600; t += 100) {
        events.addAll(quick.observe(palm: t % 200 == 0, time: ms(t)));
      }
      expect(events, contains(const PalmTriggered()));
    });
  });

  group('hasOpenPalm (confidence ≥ 0.5, height ≥ 15 %)', () {
    test('a close, confident open palm counts', () {
      expect(hasOpenPalm([hand()]), isTrue);
    });

    test('other gestures, low confidence and no gesture do not', () {
      expect(hasOpenPalm([hand(gesture: GestureType.victory)]), isFalse);
      expect(hasOpenPalm([hand(confidence: 0.45)]), isFalse);
      expect(hasOpenPalm([hand(confidence: 0.5)]), isTrue);
      expect(hasOpenPalm([]), isFalse);
      final noGesture = Hand(
        boundingBox: BoundingBox.ltrb(0, 0, 100, 200),
        score: 0.9,
        landmarks: const [],
        imageWidth: 640,
        imageHeight: 360,
      );
      expect(hasOpenPalm([noGesture]), isFalse);
    });

    test('a small hand in the background does not count', () {
      expect(hasOpenPalm([hand(height: 40)]), isFalse, reason: '11 %');
      expect(hasOpenPalm([hand(height: 54)]), isTrue, reason: '15 %');
    });

    test('any qualifying hand among several counts', () {
      expect(
        hasOpenPalm([hand(gesture: GestureType.closedFist), hand()]),
        isTrue,
      );
    });
  });

  group('HandDetectionGestureService', () {
    late Duration now;
    late StreamController<PreviewFrame> frames;
    late List<Completer<List<Hand>>> pending;
    late bool cancelled;

    HandDetectionGestureService service({bool fail = false}) =>
        HandDetectionGestureService(
          clock: () => now,
          detect: (_) {
            if (fail) return Future.error(Exception('model error'));
            final c = Completer<List<Hand>>();
            pending.add(c);
            return c.future;
          },
        );

    setUp(() {
      now = Duration.zero;
      pending = [];
      cancelled = false;
      frames = StreamController<PreviewFrame>(onCancel: () => cancelled = true);
    });

    test('drops frames while busy and within 150 ms', () async {
      final events = <PalmEvent>[];
      final sub = service().palms(frames.stream).events.listen(events.add);

      frames.add(frame); // t=0 → runs
      frames.add(frame); // busy → dropped
      await pumpEventQueue();
      expect(pending, hasLength(1));

      pending.single.complete([hand()]);
      await pumpEventQueue();
      now = ms(100);
      frames.add(frame); // < 150 ms since the last run → dropped
      await pumpEventQueue();
      expect(pending, hasLength(1));

      now = ms(150);
      frames.add(frame);
      await pumpEventQueue();
      expect(pending, hasLength(2));
      await sub.cancel();
    });

    test('a palm held for 1 s triggers; cancel stops the frames', () async {
      final events = <PalmEvent>[];
      final sub = service().palms(frames.stream).events.listen(events.add);

      for (var t = 0; t <= 1000; t += 250) {
        now = ms(t);
        frames.add(frame);
        await pumpEventQueue();
        pending.last.complete([hand()]);
        await pumpEventQueue();
      }
      expect(events.whereType<PalmTriggered>(), hasLength(1));
      expect(
        events.whereType<PalmProgress>().map((e) => e.value),
        containsAllInOrder([0.25, 0.5, 0.75, 0]),
      );

      await sub.cancel();
      expect(cancelled, isTrue);
    });

    test('a detection failure counts as no palm and is not thrown', () async {
      final events = <PalmEvent>[];
      final errors = <Object>[];
      final sub = service(fail: true)
          .palms(frames.stream)
          .events
          .listen(events.add, onError: errors.add);
      frames.add(frame);
      await pumpEventQueue();
      expect(errors, isEmpty);
      expect(events, isEmpty);
      await sub.cancel();
    });

    test('a detection finishing after cancel emits nothing', () async {
      final events = <PalmEvent>[];
      final sub = service().palms(frames.stream).events.listen(events.add);
      frames.add(frame);
      await pumpEventQueue();
      await sub.cancel();
      pending.single.complete([hand()]);
      await pumpEventQueue();
      expect(events, isEmpty);
    });

    test('rearm lets a held palm trigger again straight away', () async {
      final events = <PalmEvent>[];
      final watch = service().palms(frames.stream);
      final sub = watch.events.listen(events.add);
      Future<void> palmAt(int t) async {
        now = ms(t);
        frames.add(frame);
        await pumpEventQueue();
        pending.last.complete([hand()]);
        await pumpEventQueue();
      }

      for (var t = 0; t <= 1000; t += 200) {
        await palmAt(t);
      }
      expect(events.whereType<PalmTriggered>(), hasLength(1));
      for (var t = 1200; t <= 2200; t += 200) {
        await palmAt(t);
      }
      expect(
        events.whereType<PalmTriggered>(),
        hasLength(1),
        reason: 'held palm, cooling down',
      );

      watch.rearm();
      for (var t = 2400; t <= 3400; t += 200) {
        await palmAt(t);
      }
      expect(events.whereType<PalmTriggered>(), hasLength(2));
      await sub.cancel();
    });

    test('dispose calls the detector dispose and swallows errors', () async {
      var disposed = false;
      await HandDetectionGestureService(
        detect: (_) async => [],
        onDispose: () async => disposed = true,
      ).dispose();
      expect(disposed, isTrue);
      await expectLater(
        HandDetectionGestureService(
          detect: (_) async => [],
          onDispose: () => Future.error(Exception('boom')),
        ).dispose(),
        completes,
      );
    });
  });

  group('toCameraFrame', () {
    test('macOS ARGB (red pixel = 255 255 0 0) becomes RGBA', () {
      // 2×1, row stride 8: two red pixels as camera_macos delivers them.
      final argb = Uint8List.fromList([255, 255, 0, 0, 255, 255, 0, 0]);
      final f = toCameraFrame(
        PreviewFrame(
          width: 2,
          height: 1,
          bytesPerRow: 8,
          bytes: argb,
          order: PixelOrder.argb,
        ),
      );
      expect(f.bytes, [255, 0, 0, 255, 255, 0, 0, 255], reason: 'R G B A');
      expect(f.conversion, CameraFrameConversion.rgba2bgr);
      expect(f.strideCols, 2);
      expect(argb, [255, 255, 0, 0, 255, 255, 0, 0], reason: 'source kept');
    });

    test('BGRA (iOS) is passed through without a copy', () {
      final bgra = Uint8List.fromList([0, 0, 255, 255]);
      final f = toCameraFrame(
        PreviewFrame(width: 1, height: 1, bytesPerRow: 4, bytes: bgra),
      );
      expect(identical(f.bytes, bgra), isTrue);
      expect(f.conversion, CameraFrameConversion.bgra2bgr);
    });

    test('row padding is kept as the stride', () {
      final f = toCameraFrame(
        PreviewFrame(
          width: 2,
          height: 2,
          bytesPerRow: 16,
          bytes: Uint8List(32),
          order: PixelOrder.argb,
        ),
      );
      expect(f.strideCols, 4);
      expect(f.width, 2);
    });
  });
}
