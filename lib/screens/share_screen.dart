import 'dart:math' as math;
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../services/countdown_controller.dart';
import '../services/drive_upload_service.dart';
import '../theme/app_palette.dart';
import '../theme/theme_art.dart';
import '../theme/app_theme.dart';
import '../widgets/design_canvas.dart';
import '../widgets/themed_button.dart';

/// Shown after Print Photo (NEW, py-photobooth had a "Sent to print" popup):
/// the print status, the guest's GIF and a QR code to their Drive folder.
///
/// - [printed] false → "Couldn't print" note; the guest still gets the GIF
///   and QR.
/// - Done, or [idleTimeout] after opening → [onDone], so the next guest isn't
///   left looking at the last guest's QR code. The time left is shown at the
///   top right; taps don't extend it.
class ShareScreen extends StatefulWidget {
  const ShareScreen({
    super.key,
    required this.printed,
    required this.onDone,
    this.gif,
    this.driveFolder,
    this.idleTimeout = const Duration(seconds: 60),
  });

  /// Whether the print job was sent.
  final bool printed;
  final VoidCallback onDone;

  /// The guest's animated GIF. Null result = it couldn't be made (panel
  /// hidden); no future = feature off.
  final Future<Uint8List?>? gif;

  /// Link to the guest's session folder on Drive, shown as a QR code. Null
  /// result = upload/folder failed (panel hidden); no future = feature off.
  final Future<DriveFolder?>? driveFolder;

  /// Whole seconds.
  final Duration idleTimeout;

  @override
  State<ShareScreen> createState() => _ShareScreenState();
}

class _ShareScreenState extends State<ShareScreen> {
  late final _closing = CountdownController(
    onTick: (_) {},
    onFinished: _finish,
  );
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _closing.start(widget.idleTimeout.inSeconds);
  }

  @override
  void dispose() {
    _closing.dispose();
    super.dispose();
  }

  /// Once only: Done and the timeout can't both fire [onDone].
  void _finish() {
    if (_done) return;
    _done = true;
    _closing.stop();
    widget.onDone();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: DesignCanvas(
        background: ThemeArt.of(context).screensBackground,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(60, 20, 60, 20),
          child: Column(
            children: [
              Stack(
                alignment: Alignment.center,
                children: [
                  Text(
                    widget.printed
                        ? 'Sent to print!'
                        : "Couldn't print — please ask for help",
                    style: AppPalette.of(context).text.title,
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    heightFactor: 1,
                    child: _timeLeft(),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              Expanded(child: _panel()),
              const SizedBox(height: 30),
              ThemedButton(label: 'Done', onPressed: _finish),
            ],
          ),
        ),
      ),
    );
  }

  /// The seconds left before the next guest's turn. Only this text rebuilds
  /// each second, not the GIF or the QR code.
  Widget _timeLeft() {
    final style = AppPalette.of(context).text.label;
    return ListenableBuilder(
      listenable: _closing,
      builder: (context, _) => Text(
        'Closing in ${_closing.remaining ?? 0} s',
        key: const Key('time-left'),
        style: style,
      ),
    );
  }

  /// GIF and QR sizes on a 16:9 canvas, and the gap between them.
  static const _gifSize = Size(1000, 562), _qrBox = 500.0, _qrCode = 460.0;
  static const _gap = 80.0;

  /// How much the GIF and QR grow on taller screens: with the canvas height
  /// ([DesignCanvas.tallness]), but never wider than the canvas allows.
  double _scale(BuildContext context) => math.min(
    DesignCanvas.tallness(context),
    (DesignCanvas.width - 2 * 60) / (_gifSize.width + _gap + _qrBox),
  );

  Widget _panel() {
    return Builder(
      builder: (context) {
        final k = _scale(context);
        return Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (widget.gif case final gif?) _gifPanel(gif, k),
            if (widget.gif != null && widget.driveFolder != null)
              const SizedBox(width: _gap),
            if (widget.driveFolder case final folder?) _qrPanel(folder, k),
          ],
        );
      },
    );
  }

  /// "Your GIF": the looping animation (Flutter plays animated GIFs
  /// natively).
  Widget _gifPanel(Future<Uint8List?> gif, double k) => _LoadingPanel(
    future: gif,
    title: 'Your GIF',
    size: _gifSize * k,
    fill: AppColors.disabledFill,
    // Fills the box (contain), whatever the GIF's own size.
    builder: (bytes) => SizedBox.expand(
      child: Image.memory(
        bytes,
        key: const ValueKey('guest-gif'),
        fit: BoxFit.contain,
        gaplessPlayback: true,
        filterQuality: FilterQuality.medium,
      ),
    ),
  );

  /// "Scan for your photos": a QR code linking to the Drive folder.
  Widget _qrPanel(Future<DriveFolder?> folder, double k) => _LoadingPanel(
    future: folder,
    title: 'Scan for your photos',
    size: Size.square(_qrBox * k),
    fill: Colors.white,
    builder: (ready) => QrImageView(
      key: const ValueKey('drive-qr'),
      data: ready.url.toString(),
      size: _qrCode * k,
      backgroundColor: Colors.white,
    ),
  );
}

/// A titled, gold-bordered box: a spinner while [future] runs, then
/// [builder]'s result. Hidden if it ends with null (couldn't be made).
class _LoadingPanel<T extends Object> extends StatelessWidget {
  const _LoadingPanel({
    required this.future,
    required this.title,
    required this.size,
    required this.fill,
    required this.builder,
  });

  final Future<T?> future;
  final String title;
  final Size size;
  final Color fill;
  final Widget Function(T value) builder;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return FutureBuilder<T?>(
      future: future,
      builder: (context, snapshot) {
        final done = snapshot.connectionState == ConnectionState.done;
        final value = snapshot.data;
        if (done && value == null) return const SizedBox.shrink();
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // No wider than the box, whatever the pack's font.
            SizedBox(
              width: size.width,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(title, style: palette.text.button),
              ),
            ),
            const SizedBox(height: 12),
            Container(
              width: size.width,
              height: size.height,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: fill,
                border: Border.all(color: palette.gold, width: 3),
              ),
              child: value == null
                  ? CircularProgressIndicator(color: palette.gold)
                  : builder(value),
            ),
          ],
        );
      },
    );
  }
}
