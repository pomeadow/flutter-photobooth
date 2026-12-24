import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../services/camera/camera_service.dart';
import '../services/countdown_controller.dart';
import '../services/gesture_service.dart';
import '../services/sound_service.dart';
import '../theme/app_palette.dart';
import '../theme/theme_art.dart';
import '../widgets/badge_label.dart';
import '../widgets/design_canvas.dart';
import '../widgets/flash_overlay.dart';
import '../widgets/themed_button.dart';
import '../widgets/camera_timer.dart';

/// Live mirrored preview, countdown, and automatic capture of
/// [photosToTake] photos.
///
/// Port of py-photobooth `ui/camera_screen.py`:
/// - first countdown [firstCountdown] (10 s), then [nextCountdown] (10 s)
/// - the timer sound at [timerSoundAt] (3) seconds left
/// - at zero: capture, flash, stop the timer sound, shutter, save; after the last photo
///   → [onDone]
///
/// Fixes over Python:
/// - the countdown waits until the camera is ready;
/// - a failed capture or save shows a message and retries (Python stalled);
/// - Capture cancels the running countdown (Python could take an extra
///   photo);
/// - no blocking event loop — async delays only.
///
/// Hand gestures (step 23, new): with [palms], an open palm held ~1 s cuts
/// the countdown short to [gestureCountdown]. A gold ring fills while
/// the palm is held.
///
/// With [autoStart] false (the admin's "Auto countdown" off), nothing counts
/// down by itself: the guest starts each photo with a palm, or with the
/// Capture button.
///
/// A new [CameraScreen] is built for each visit, so `initState`/`dispose` are
/// Python's `on_enter`/`on_exit`.
class CameraScreen extends StatefulWidget {
  const CameraScreen({
    super.key,
    required this.camera,
    required this.sounds,
    required this.onPhoto,
    required this.onBack,
    required this.onDone,
    this.photosToTake = 4,
    this.firstCountdown = 10,
    this.nextCountdown = 10,
    this.timerSoundAt = 3,
    this.showCaptureButton = true,
    this.palms,
    this.autoStart = true,
    this.gestureCountdown = 2,
    this.takePhoto,
    this.flashFirst = false,
  });

  final CameraService camera;
  final SoundService sounds;

  /// Saves a captured photo (the app shell writes it to the session).
  /// Throwing makes the screen retry that photo.
  final Future<void> Function(CapturedPhoto photo) onPhoto;
  final VoidCallback onBack;

  /// All [photosToTake] photos are saved.
  final VoidCallback onDone;

  final int photosToTake;
  final int firstCountdown;
  final int nextCountdown;
  final int timerSoundAt;

  /// Python showed a "Capture" button to shoot without waiting.
  final bool showCaptureButton;

  /// Open-palm events from the gesture service. Null = no gestures (today's
  /// behaviour). Subscribed for the screen's lifetime, which is what runs the
  /// camera's frame stream.
  final PalmWatch? palms;

  /// Count down by itself. When false, wait for a palm or the Capture
  /// button before each photo. Treated as true when there is neither (no
  /// [palms] and no [showCaptureButton]), so the booth can always take
  /// photos.
  final bool autoStart;

  /// The countdown a palm starts or cuts down to (2 s). A palm only acts
  /// while more than this is left.
  final int gestureCountdown;

  /// Takes each photo; null = [camera]'s own `capture()`. The shell passes
  /// the camera server's capture (with the preview frame as fallback).
  final Future<CapturedPhoto> Function()? takePhoto;

  /// Flash and play the shutter when the photo is requested, then show
  /// [savingNotice] until it arrives. For [takePhoto]s that take a while
  /// after the shot (the camera server: the shutter fires at the request,
  /// the JPEG arrives ~2 s later). False = flash once the photo is in.
  final bool flashFirst;

  static const savingNotice = 'Saving your photo…';

  @override
  State<CameraScreen> createState() => _CameraScreenState();
}

class _CameraScreenState extends State<CameraScreen> {
  late final CountdownController _countdown = CountdownController(
    onTick: (remaining) {
      if (remaining == widget.timerSoundAt) {
        unawaited(widget.sounds.playTimer());
      }
    },
    onFinished: _capture,
  );
  final FlashController _flash = FlashController();

  final ValueNotifier<double> _palmProgress = ValueNotifier(0);
  StreamSubscription<PalmEvent>? _palmSubscription;

  int _taken = 0;
  bool _capturing = false;
  bool _done = false;
  String? _notice;

  CameraService get _camera => widget.camera;

  bool get _autoStart =>
      widget.autoStart || (widget.palms == null && !widget.showCaptureButton);

  /// Waiting for the guest (a palm or Capture) to start the next photo.
  bool get _waiting =>
      !_autoStart && !_done && !_capturing && !_countdown.isRunning;

  /// What to do to take the next photo, while [_waiting].
  String get _hint => widget.palms != null ? _palmHint : _captureHint;

  @override
  void initState() {
    super.initState();
    _camera.status.addListener(_onCameraStatus);
    _palmSubscription = widget.palms?.events.listen(_onPalm);
    _onCameraStatus();
  }

  @override
  void dispose() {
    unawaited(_palmSubscription?.cancel());
    _palmProgress.dispose();
    _camera.status.removeListener(_onCameraStatus);
    _countdown.dispose();
    _flash.dispose();
    unawaited(widget.sounds.stopTimer(fade: Duration.zero));
    super.dispose();
  }

  void _onCameraStatus() {
    if (!mounted || _done) return;
    final status = _camera.status.value;
    if (status is CameraReady) {
      if (_autoStart && !_countdown.isRunning && !_capturing) {
        _startCountdown();
      }
    } else if (status is CameraError) {
      _countdown.stop();
      unawaited(widget.sounds.stopTimer(fade: Duration.zero));
    }
    setState(() {});
  }

  void _startCountdown() {
    _countdown.start(
      _taken == 0 ? widget.firstCountdown : widget.nextCountdown,
    );
    widget.palms?.rearm();
  }

  void _onPalm(PalmEvent event) {
    if (!mounted) return;
    switch (event) {
      case PalmProgress(:final value):
        _palmProgress.value = _palmUsable ? value : 0;
      case PalmTriggered():
        _palmProgress.value = 0;
        if (_palmUsable) _palmShortcut();
    }
  }

  /// A palm can start or shorten a countdown right now.
  bool get _palmUsable {
    if (_capturing || _done || !_camera.isReady) return false;
    final remaining = _countdown.remaining;
    return !_countdown.isRunning ||
        (remaining != null && remaining > widget.gestureCountdown);
  }

  /// Starts the [CameraScreen.gestureCountdown], or cuts the running one down
  /// to it. The timer sound plays at [CameraScreen.timerSoundAt] seconds
  /// left; a countdown shorter than that never reaches it, so the sound is
  /// started here then, unless it already plays.
  void _palmShortcut() {
    final remaining = _countdown.remaining;
    final timerPlaying =
        _countdown.isRunning &&
        remaining != null &&
        remaining <= widget.timerSoundAt;
    setState(() {
      _notice = null;
      _countdown.start(widget.gestureCountdown);
    });
    final reachesSound = widget.gestureCountdown >= widget.timerSoundAt;
    if (!timerPlaying && !reachesSound) unawaited(widget.sounds.playTimer());
  }

  /// Manual Capture button: shoot now, cancelling the countdown.
  void _captureNow() {
    if (_capturing || !_camera.isReady) return;
    _countdown.stop();
    _capture();
  }

  Future<void> _capture() async {
    if (_capturing || _done || !mounted) return;
    setState(() {
      _capturing = true;
      _notice = null;
    });
    try {
      if (widget.flashFirst) {
        _shutter();
        setState(() => _notice = CameraScreen.savingNotice);
      }
      final CapturedPhoto photo;
      try {
        photo = await (widget.takePhoto ?? _camera.capture)();
      } on CameraException {
        _retry("Oops — let's try that again");
        return;
      }
      if (!mounted) return;
      if (widget.flashFirst) {
        setState(() => _notice = null);
      } else {
        _shutter();
      }

      try {
        await widget.onPhoto(photo);
      } catch (error) {
        debugPrint('CameraScreen: saving photo failed: $error');
        _retry("Couldn't save that one — let's try again");
        return;
      }
      if (!mounted) return;
      setState(() => _taken++);

      // Let the flash finish before moving on.
      await Future<void>.delayed(const Duration(milliseconds: 300));
      if (!mounted) return;

      if (_taken >= widget.photosToTake) {
        _done = true;
        _palmProgress.value = 0;
        widget.onDone();
      } else if (_autoStart) {
        _startCountdown();
      } else {
        widget.palms?.rearm(); // waiting for the next palm
      }
    } finally {
      if (mounted) setState(() => _capturing = false);
    }
  }

  void _shutter() {
    unawaited(_flash.flash());
    unawaited(widget.sounds.stopTimer());
    unawaited(widget.sounds.playShutter());
  }

  void _retry(String message) {
    if (!mounted) return;
    unawaited(widget.sounds.stopTimer(fade: Duration.zero));
    setState(() => _notice = message);
    // Without auto-start, the guest retries with a palm.
    if (_autoStart && _camera.isReady) _countdown.start(widget.nextCountdown);
    widget.palms?.rearm();
  }

  void _back() {
    _countdown.stop();
    widget.onBack();
  }

  @override
  Widget build(BuildContext context) {
    final status = _camera.status.value;
    return Scaffold(
      body: DesignCanvas(
        background: ThemeArt.of(context).screensBackground,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(30, 30, 30, 20),
          child: Column(
            children: [
              SizedBox(height: 160, child: _topBar(status)),
              const SizedBox(height: 30),
              Expanded(child: _preview(context, status)),
            ],
          ),
        ),
      ),
    );
  }

  /// Back | counter | timer | Capture (Python: 1:2:2:1; wider sides here, so
  /// the buttons keep their size), with the buttons at the outer edges.
  Widget _topBar(CameraStatus status) {
    return Row(
      children: [
        Expanded(
          flex: 2,
          child: Align(
            alignment: Alignment.centerLeft,
            child: _barButton(
              ThemedButton(label: 'Back', back: true, onPressed: _back),
            ),
          ),
        ),
        Expanded(
          flex: 3,
          child: Center(
            // Taller than the 160 px bar, like the timer tree.
            child: OverflowBox(
              maxHeight: BadgeLabel.counterArtSize.height,
              child: BadgeLabel.counter(
                taken: _taken,
                total: widget.photosToTake,
              ),
            ),
          ),
        ),
        Expanded(
          flex: 3,
          child: Center(
            child: ListenableBuilder(
              listenable: _countdown,
              builder: (context, _) {
                final remaining = _countdown.remaining;
                // At 0 the photo is being taken: no number.
                if (remaining == null || remaining == 0) {
                  return const SizedBox.shrink();
                }
                // Taller than the 160 px bar: it overhangs into the margin
                // above and the gap below, without pushing the preview down.
                return OverflowBox(
                  maxHeight: 220,
                  child: CameraTimer(seconds: remaining, height: 220),
                );
              },
            ),
          ),
        ),
        Expanded(
          flex: 2,
          child: Align(
            alignment: Alignment.centerRight,
            child: widget.showCaptureButton
                ? _barButton(
                    ThemedButton(
                      label: 'Capture',
                      instant: true,
                      onPressed: status is CameraReady && !_capturing
                          ? _captureNow
                          : null,
                    ),
                  )
                : const SizedBox.shrink(),
          ),
        ),
      ],
    );
  }

  /// A button as tall as the plain photo counter; shrinks only if its label
  /// is too wide for the bar.
  Widget _barButton(ThemedButton button) => FittedBox(
    fit: BoxFit.scaleDown,
    child: SizedBox(height: BadgeLabel.counterHeight, child: button),
  );

  Widget _preview(BuildContext context, CameraStatus status) {
    return Stack(
      fit: StackFit.expand,
      children: [
        FlashOverlay(
          controller: _flash,
          // Mirrored like Python's preview; saved photos are not mirrored.
          child: Transform.flip(
            flipX: true,
            child: _camera.buildPreview(context),
          ),
        ),
        // Debug builds: which camera is in use (guests never see this).
        if (kDebugMode && _camera.deviceName != null)
          Positioned(
            left: 20,
            top: 20,
            child: Container(
              key: const Key('camera-name'),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              color: Colors.black54,
              child: Text(
                _camera.deviceName!,
                style: AppPalette.of(context).text.label
                    .copyWith(color: Colors.white, fontSize: 20),
              ),
            ),
          ),
        Positioned(
          right: 30,
          bottom: 30,
          child: ValueListenableBuilder(
            valueListenable: _palmProgress,
            builder: (context, progress, _) => progress <= 0
                ? const SizedBox.shrink()
                : _PalmRing(progress: progress),
          ),
        ),
        if (_message(status) case final message?)
          Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 20),
              decoration: BoxDecoration(
                color: AppPalette.of(context).red.withValues(alpha: 0.9),
                borderRadius: const BorderRadius.all(Radius.circular(20)),
                border: Border.all(
                  color: AppPalette.of(context).gold,
                  width: 3,
                ),
              ),
              child: Text(
                message,
                textAlign: TextAlign.center,
                style: AppPalette.of(context).text.button,
              ),
            ),
          ),
      ],
    );
  }

  String? _message(CameraStatus status) => switch (status) {
    CameraIdle() || CameraStarting() => 'Starting camera…',
    CameraError(:final message) =>
      'Camera problem — please ask for help\n($message)',
    CameraReady() =>
      _notice != null && _waiting
          ? '$_notice\n$_hint'
          : _notice ?? (_waiting ? _hint : null),
  };

  static const _palmHint = 'Hold up an open hand ✋ to take a photo';
  static const _captureHint = 'Tap Capture to take a photo';
}

/// A hand in a red circle with a gold ring that fills as the palm is held.
class _PalmRing extends StatelessWidget {
  const _PalmRing({required this.progress});

  final double progress;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      key: const Key('palm-ring'),
      width: 160,
      height: 160,
      child: Stack(
        fit: StackFit.expand,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              color: AppPalette.of(context).red.withValues(alpha: 0.9),
              shape: BoxShape.circle,
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(6),
            child: CircularProgressIndicator(
              value: progress,
              strokeWidth: 12,
              color: AppPalette.of(context).gold,
              backgroundColor: AppPalette.of(context).gold
                  .withValues(alpha: 0.25),
            ),
          ),
          Center(
            child: Icon(
              Icons.back_hand,
              size: 72,
              color: AppPalette.of(context).gold,
            ),
          ),
        ],
      ),
    );
  }
}
