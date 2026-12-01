import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:hand_detection/hand_detection.dart';

import 'camera/camera_service.dart';

/// Thresholds for the open-palm trigger, in one place so they can be tuned
/// at a test event.
class GestureTuning {
  const GestureTuning({
    this.hold = const Duration(seconds: 1),
    this.cooldown = const Duration(seconds: 2),
    this.minShare = 0.65,
    this.minConfidence = 0.5,
    this.minHandHeight = 0.15,
    this.minInterval = const Duration(milliseconds: 150),
    this.maxDim = 640,
  });

  /// How long the palm must be held before it triggers. Also the length of
  /// the rolling window [minShare] is measured over.
  final Duration hold;

  /// No new trigger this long after the last one.
  final Duration cooldown;

  /// Share of the checks in the last [hold] that must see a palm (about
  /// 4 of 6). Scattered misses (borderline confidence) only slow the ring
  /// down; they don't reset it.
  final double minShare;

  /// Minimum gesture confidence (0..1) for an open palm. The first real
  /// run saw a held palm at about 0.5–0.65, so 0.7 was too strict; the 1 s
  /// [hold] and [minHandHeight] guard against false triggers.
  final double minConfidence;

  /// Minimum hand height as a fraction of the frame height, to ignore people
  /// in the background.
  final double minHandHeight;

  /// At most one detection per this interval (~6 per second); frames in
  /// between are dropped.
  final Duration minInterval;

  /// Frames are downscaled to this longest side (in the detector's isolate)
  /// before detection.
  final int maxDim;
}

/// What [GestureService.palms] reports.
sealed class PalmEvent {
  const PalmEvent();
}

/// How far through [GestureTuning.hold] the current palm is (0..1), for the
/// progress ring. 0 means no palm (hide the ring).
class PalmProgress extends PalmEvent {
  const PalmProgress(this.value);
  final double value;

  @override
  bool operator ==(Object other) =>
      other is PalmProgress && other.value == value;

  @override
  int get hashCode => value.hashCode;

  @override
  String toString() => 'PalmProgress($value)';
}

/// A deliberate open palm: held for [GestureTuning.hold].
class PalmTriggered extends PalmEvent {
  const PalmTriggered();

  @override
  bool operator ==(Object other) => other is PalmTriggered;

  @override
  int get hashCode => 0;

  @override
  String toString() => 'PalmTriggered()';
}

/// One watch on the camera for open palms: the [events], plus [rearm] to
/// start afresh.
class PalmWatch {
  PalmWatch(this.events, {this._rearm});

  /// Palm progress and triggers. Cancelling the subscription stops the
  /// camera's frame stream.
  final Stream<PalmEvent> events;
  final void Function()? _rearm;

  /// Forgets the current hold, the cooldown and the "lower your hand first"
  /// rule, so the next palm counts from scratch. The camera screen calls
  /// this at each new countdown (user's decision: re-arm at each photo, so
  /// a guest who keeps a palm up can trigger every photo).
  void rearm() => _rearm?.call();
}

/// Watches camera frames for a deliberate open palm.
abstract class GestureService {
  /// Watches [frames] for open palms. Cancelling the events subscription
  /// cancels [frames] (which stops the camera's frame stream).
  PalmWatch palms(Stream<PreviewFrame> frames);

  Future<void> dispose();
}

/// Turns per-check "palm seen?" observations into [PalmEvent]s, using a
/// rolling window ("most checks"). Pure, so it's tested without the model.
///
/// - A run starts at the first palm sighting. It triggers once it has lasted
///   [GestureTuning.hold] **and** at least [GestureTuning.minShare] of the
///   checks in the last [GestureTuning.hold] saw a palm (and there were at
///   least 3 checks). Misses in between don't reset it.
/// - The run resets when a whole window passes with no palm (hand gone).
/// - After a trigger, the palm must be gone for a whole window before it can
///   trigger again (a held hand fires once), and nothing counts for
///   [GestureTuning.cooldown].
/// - Progress (for the ring) is the smaller of "time held / hold" and
///   "share / minShare", so it only fills while the palm is mostly seen.
class PalmDebouncer {
  PalmDebouncer([this.tuning = const GestureTuning()]);

  final GestureTuning tuning;

  /// Checks inside the window: (time, palm seen).
  final List<(Duration, bool)> _window = [];
  Duration? _runStart;
  Duration? _lastTrigger;
  bool _armed = true;
  double _progress = 0;

  /// Starts afresh: no hold in progress, no cooldown, armed. The ring
  /// value is kept, so the next observation reports any change.
  void reset() {
    _window.clear();
    _runStart = null;
    _lastTrigger = null;
    _armed = true;
  }

  /// Feeds one observation made at [time] (a monotonic clock). Returns the
  /// events to emit, possibly none.
  List<PalmEvent> observe({required bool palm, required Duration time}) {
    _window
      ..add((time, palm))
      ..removeWhere((o) => time - o.$1 >= tuning.hold);
    final hits = _window.where((o) => o.$2).length;

    if (hits == 0) {
      // No palm for a whole window: the hand is gone.
      _runStart = null;
      _armed = true;
      return _setProgress(0);
    }

    final lastTrigger = _lastTrigger;
    final coolingDown =
        lastTrigger != null && time - lastTrigger < tuning.cooldown;
    if (!_armed || coolingDown) {
      _runStart = null;
      return _setProgress(0);
    }

    final runStart = _runStart ??= time;
    final timeShare =
        (time - runStart).inMicroseconds / tuning.hold.inMicroseconds;
    final share = hits / _window.length;
    if (timeShare >= 1 && share >= tuning.minShare && _window.length >= 3) {
      _armed = false;
      _lastTrigger = time;
      _runStart = null;
      return [..._setProgress(0), const PalmTriggered()];
    }
    final progress = math.min(timeShare, share / tuning.minShare);
    // Never show a full ring without a trigger.
    return _setProgress(progress.clamp(0.0, 0.99));
  }

  List<PalmEvent> _setProgress(double value) {
    if (value == _progress) return const [];
    _progress = value;
    return [PalmProgress(value)];
  }
}

/// Whether [hands] contains a deliberate open palm: the gesture is
/// [GestureType.openPalm] with enough confidence, and the hand is big enough
/// in the frame (close to the camera, not in the background).
bool hasOpenPalm(
  List<Hand> hands, [
  GestureTuning tuning = const GestureTuning(),
]) {
  for (final hand in hands) {
    final gesture = hand.gesture;
    if (gesture == null || gesture.type != GestureType.openPalm) continue;
    if (gesture.confidence < tuning.minConfidence) continue;
    if (hand.imageHeight <= 0) continue;
    // The box can be rotated; use its vertical extent.
    final ys = [for (final c in hand.boundingBox.corners) c.y];
    final height = ys.reduce(math.max) - ys.reduce(math.min);
    if (height / hand.imageHeight >= tuning.minHandHeight) return true;
  }
  return false;
}

/// [frame] as `hand_detection`'s camera frame. The BGR conversion and
/// downscale then run in the detector's isolate.
///
/// The package converts BGRA and RGBA but not ARGB (macOS), so ARGB is
/// shifted left by one byte: A R G B A R G B … read from byte 1 is
/// R G B A R G B A …, i.e. RGBA. That's one copy of the frame, with the last
/// (missing) alpha byte set to 255.
CameraFrame toCameraFrame(PreviewFrame frame) {
  final Uint8List bytes;
  final bool isBgra;
  switch (frame.order) {
    case PixelOrder.bgra:
      bytes = frame.bytes;
      isBgra = true;
    case PixelOrder.argb:
      final src = frame.bytes;
      bytes = Uint8List(src.length)
        ..setRange(0, src.length - 1, src, 1)
        ..[src.length - 1] = 255;
      isBgra = false;
  }
  return prepareCameraFrame(
    width: frame.width,
    height: frame.height,
    planes: [(bytes: bytes, rowStride: frame.bytesPerRow, pixelStride: 4)],
    isBgra: isBgra,
  )!;
}

/// One hand for the debug log: gesture, confidence and height (fraction of
/// the frame).
String describeHand(Hand hand) {
  final ys = [for (final c in hand.boundingBox.corners) c.y];
  final height = hand.imageHeight <= 0
      ? 0
      : (ys.reduce(math.max) - ys.reduce(math.min)) / hand.imageHeight;
  final g = hand.gesture;
  final gesture = g == null
      ? 'no gesture'
      : '${g.type.name} ${g.confidence.toStringAsFixed(2)}';
  return '$gesture, height ${height.toStringAsFixed(2)}, '
      'score ${hand.score.toStringAsFixed(2)}';
}

/// Runs hand detection on one frame.
typedef DetectHands = Future<List<Hand>> Function(PreviewFrame frame);

/// The real [GestureService], on `hand_detection` (MediaPipe models on
/// LiteRT, inference in the package's background isolate).
///
/// - Processes at most one frame per [GestureTuning.minInterval] and drops
///   frames while a detection is running, never queueing them.
/// - Never throws: a failed detection is logged and counts as "no palm".
class HandDetectionGestureService implements GestureService {
  HandDetectionGestureService({
    required this._detect,
    this.tuning = const GestureTuning(),
    this._onDispose,
    Duration Function()? clock,
  }) : _clock = clock ?? _stopwatchClock();

  /// Loads the models. Can take a moment, so call it at app launch.
  /// Throws if the models can't be loaded; the caller decides to run without
  /// gestures.
  static Future<HandDetectionGestureService> load({
    GestureTuning tuning = const GestureTuning(),
  }) async {
    final detector = await HandDetector.create(
      enableGestures: true,
      // Report the classifier's top gesture at any confidence (the package
      // calls everything below this "unknown"); hasOpenPalm applies
      // [GestureTuning.minConfidence] itself.
      gestureMinConfidence: 0,
      // A guest's raised hand, perhaps two people's.
      maxDetections: 4,
    );
    return HandDetectionGestureService(
      tuning: tuning,
      detect: (frame) => detector.detectFromCameraFrame(
        toCameraFrame(frame),
        maxDim: tuning.maxDim,
      ),
      onDispose: detector.dispose,
    );
  }

  final GestureTuning tuning;
  final DetectHands _detect;
  final Future<void> Function()? _onDispose;
  final Duration Function() _clock;

  static Duration Function() _stopwatchClock() {
    final stopwatch = Stopwatch()..start();
    return () => stopwatch.elapsed;
  }

  @override
  PalmWatch palms(Stream<PreviewFrame> frames) {
    final debouncer = PalmDebouncer(tuning);
    late final StreamController<PalmEvent> out;
    StreamSubscription<PreviewFrame>? subscription;
    var busy = false;
    Duration? lastRun;
    var loggedFailure = false;

    // Debug builds: a summary every few seconds, to see whether frames
    // arrive and what the model reports.
    var framesSeen = 0;
    var detections = 0;
    Duration? lastLog;
    String lastFrame = '-';
    String lastHands = 'none';
    void maybeLog() {
      if (!kDebugMode) return;
      final now = _clock();
      final last = lastLog;
      if (last != null && now - last < const Duration(seconds: 3)) return;
      lastLog = now;
      debugPrint(
        'GestureService: $framesSeen frames, $detections detections; '
        'last frame $lastFrame; hands: $lastHands',
      );
      framesSeen = 0;
      detections = 0;
    }

    Future<void> process(PreviewFrame frame) async {
      busy = true;
      try {
        bool palm;
        try {
          final hands = await _detect(frame);
          detections++;
          if (kDebugMode) {
            lastFrame =
                '${frame.width}x${frame.height} (row ${frame.bytesPerRow}, '
                '${frame.bytes.length} bytes)';
            lastHands = hands.isEmpty
                ? 'none'
                : hands.map(describeHand).join(', ');
          }
          palm = hasOpenPalm(hands, tuning);
        } catch (error) {
          if (!loggedFailure) {
            loggedFailure = true;
            debugPrint('GestureService: detection failed: $error');
          }
          palm = false;
        }
        if (out.isClosed || subscription == null) return;
        for (final event in debouncer.observe(palm: palm, time: _clock())) {
          out.add(event);
        }
      } finally {
        busy = false;
      }
    }

    out = StreamController<PalmEvent>(
      onListen: () {
        subscription = frames.listen(
          (frame) {
            framesSeen++;
            maybeLog();
            final now = _clock();
            final last = lastRun;
            if (busy || (last != null && now - last < tuning.minInterval)) {
              return;
            }
            lastRun = now;
            unawaited(process(frame));
          },
          onError: (Object error) =>
              debugPrint('GestureService: frame stream error: $error'),
        );
      },
      onCancel: () async {
        final s = subscription;
        subscription = null;
        await s?.cancel();
      },
    );
    return PalmWatch(out.stream, rearm: debouncer.reset);
  }

  @override
  Future<void> dispose() async {
    try {
      await _onDispose?.call();
    } catch (error) {
      debugPrint('GestureService: dispose failed: $error');
    }
  }
}
