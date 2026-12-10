import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/theme_art.dart';
import '../widgets/design_canvas.dart';
import '../widgets/tree_start_button.dart';

/// First screen: full-screen background with the three-trees START button.
///
/// Port of py-photobooth `ui/title_screen.py`. The screen only reports the
/// tap via [onStart]; creating the session and navigating to the camera is
/// the app shell's job (Python's main window handled `create_session_signal`).
///
/// Step 26: holding the screen's top-left corner for [adminHold] calls
/// [onAdmin] (the shell then asks for the PIN). The corner is invisible and
/// sits on the screen itself, not the centred 1920×1080 canvas, so it is the
/// real corner on any screen shape.
class TitleScreen extends StatelessWidget {
  const TitleScreen({super.key, required this.onStart, this.onAdmin});

  /// Called when START is tapped. Null disables the button (e.g. while the
  /// app is still loading).
  final VoidCallback? onStart;

  /// Called after holding the top-left corner. Null = no admin corner.
  final VoidCallback? onAdmin;

  static const adminHold = Duration(seconds: 3);
  static const adminCorner = 200.0;

  @override
  Widget build(BuildContext context) {
    final onAdmin = this.onAdmin;
    return Scaffold(
      body: Stack(
        children: [
          DesignCanvas(
            background: ThemeArt.of(context).titleBackground,
            child: Padding(
              // Python: setContentsMargins(100, 0, 100, 80), bottom-centre.
              padding: const EdgeInsets.fromLTRB(100, 0, 100, 80),
              child: Align(
                alignment: Alignment.bottomCenter,
                child: TreeStartButton(label: 'START', onPressed: onStart),
              ),
            ),
          ),
          if (onAdmin != null)
            Positioned(
              left: 0,
              top: 0,
              width: adminCorner,
              height: adminCorner,
              child: AdminCorner(hold: adminHold, onHeld: onAdmin),
            ),
        ],
      ),
    );
  }
}

/// The hidden admin corner: counts a press held [hold] long anywhere inside
/// it, with any pointer (touch, mouse, pen, trackpad click). Uses raw
/// pointer events, so no gesture can win over it and small wobbles don't
/// cancel it; leaving the corner or lifting does.
///
/// After [showAfter] a ring fills up in the corner, so the admin sees the
/// hold is counting (guests tapping the corner see nothing).
class AdminCorner extends StatefulWidget {
  const AdminCorner({
    super.key = const Key('admin-corner'),
    required this.hold,
    required this.onHeld,
    this.showAfter = const Duration(milliseconds: 500),
  });

  final Duration hold;
  final VoidCallback onHeld;
  final Duration showAfter;

  @override
  State<AdminCorner> createState() => _AdminCornerState();
}

class _AdminCornerState extends State<AdminCorner>
    with SingleTickerProviderStateMixin {
  /// Only draws the ring; [_timer] decides, timed from the press itself.
  late final AnimationController _progress = AnimationController(
    vsync: this,
    duration: widget.hold,
  );
  Timer? _timer;
  int? _pointer;

  @override
  void dispose() {
    _timer?.cancel();
    _progress.dispose();
    super.dispose();
  }

  void _down(PointerDownEvent event) {
    if (_pointer != null) return;
    _pointer = event.pointer;
    _log('press started');
    _progress.forward(from: 0);
    _timer = Timer(widget.hold, () {
      _log('held ${widget.hold.inSeconds} s → admin');
      _reset();
      widget.onHeld();
    });
  }

  void _end(PointerEvent event) {
    if (event.pointer != _pointer) return;
    if (_timer?.isActive ?? false) _log('released early');
    _reset();
  }

  void _move(PointerMoveEvent event) {
    if (event.pointer != _pointer) return;
    final size = context.size;
    if (size != null && !(Offset.zero & size).contains(event.localPosition)) {
      _log('left the corner');
      _reset();
    }
  }

  void _reset() {
    _timer?.cancel();
    _timer = null;
    _pointer = null;
    _progress.reset();
  }

  static void _log(String message) {
    if (kDebugMode) debugPrint('Admin corner: $message');
  }

  @override
  Widget build(BuildContext context) {
    final shownFrom =
        widget.showAfter.inMicroseconds / widget.hold.inMicroseconds;
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: _down,
      onPointerMove: _move,
      onPointerUp: _end,
      onPointerCancel: _end,
      child: AnimatedBuilder(
        animation: _progress,
        builder: (context, _) {
          final t = _progress.value;
          if (t < shownFrom) return const SizedBox.expand();
          return Padding(
            padding: const EdgeInsets.all(24),
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                key: const Key('admin-corner-ring'),
                width: 56,
                height: 56,
                child: CircularProgressIndicator(
                  value: (t - shownFrom) / (1 - shownFrom),
                  strokeWidth: 6,
                  color: Colors.white,
                  backgroundColor: Colors.black26,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
