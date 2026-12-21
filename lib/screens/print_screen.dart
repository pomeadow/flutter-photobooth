import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../theme/app_palette.dart';
import '../theme/theme_art.dart';
import '../widgets/design_canvas.dart';
import '../widgets/name_keyboard.dart';
import '../widgets/step_selector.dart';
import '../widgets/sheet_close_up.dart';
import '../widgets/start_over_bar.dart';
import '../widgets/themed_button.dart';
import '../widgets/themed_dialog.dart';

/// Shows the guest's strip, lets them choose how many strips to print, and
/// prints.
///
/// Port of py-photobooth `ui/print_screen.py`:
/// - "Your photo is ready to be printed!", preview strip + "Number of prints" stepper
///   (starts 1, min 1, step 1, max [maxPrints]; Python: 2, 2, 2, no max);
/// - Back to Templates / Print Photo; Start Over at the bottom left, which asks first;
/// - "Sent to print" popup with OK — unless [onPrinted] is given: then the
///   app shell moves on to the share screen (GIF + QR), even if printing
///   failed.
///
/// The screen only drives the UI: [buildSheet] makes the full print sheet
/// and [printSheet] saves + prints it (the app shell does both). With the
/// popup, every Print press prints again, as in Python; with [onPrinted],
/// there's one print per visit to this screen.
///
/// New: the guest types their name (required: the print server wants it) on
/// a big on-screen keyboard; Print stays disabled until there is one.
///
/// Fixes: the print count starts at 1 for every guest (Python kept the last
/// guest's count); Print is disabled while a job is being sent; errors show
/// a message (or go to [onPrinted]) instead of crashing.
class PrintScreen extends StatefulWidget {
  const PrintScreen({
    super.key,
    required this.buildSheet,
    required this.printSheet,
    required this.onBack,
    required this.onStartOver,
    this.onPrinted,
    this.previewFull = false,
    this.initialName = '',
    this.onNameChanged,
  });

  /// The most sheets one guest can print at a time.
  static const maxPrints = 10;

  /// The guest's name so far (kept by the shell across Back to Templates).
  final String initialName;

  /// Every change to the name.
  final ValueChanged<String>? onNameChanged;

  /// Show the whole sheet instead of its left half (one strip). For frames
  /// whose two strips differ (`FrameLayout.previewFull`).
  final bool previewFull;

  /// Builds the full composite. The screen owns and disposes the image.
  final Future<ui.Image> Function() buildSheet;

  /// Saves and prints [sheet] for [prints] copies, with the guest's [name].
  /// Throw to report failure.
  final Future<void> Function(ui.Image sheet, int prints, String name)
  printSheet;

  /// Back to Templates.
  final VoidCallback onBack;
  final VoidCallback onStartOver;

  /// After Print: `true` = sent to the printer, `false` = it failed. Null =
  /// stay here and show the "Sent to print" popup (no GIF or QR to share).
  final void Function(bool printed)? onPrinted;

  @override
  State<PrintScreen> createState() => _PrintScreenState();
}

class _PrintScreenState extends State<PrintScreen> {
  ui.Image? _sheet;
  bool _failed = false;
  bool _printing = false;
  int _prints = 1;
  late String _name = widget.initialName;

  /// The name keyboard is open.
  bool _typing = false;

  /// The close-up of [_sheet] is open.
  bool _closeUp = false;

  bool get _hasName => _name.trim().isNotEmpty;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _sheet?.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final sheet = await widget.buildSheet();
      if (!mounted) {
        sheet.dispose();
        return;
      }
      setState(() => _sheet = sheet);
    } catch (error) {
      debugPrint('PrintScreen: building the sheet failed: $error');
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _print() async {
    final sheet = _sheet;
    if (sheet == null || _printing || !_hasName) return;
    setState(() => _printing = true);
    var printed = true;
    try {
      await widget.printSheet(sheet, _prints, _name.trim());
    } catch (error) {
      debugPrint('PrintScreen: printing failed: $error');
      printed = false;
    }
    if (!mounted) return;
    setState(() => _printing = false);
    if (widget.onPrinted case final onPrinted?) return onPrinted(printed);
    await _showMessage(
      printed ? 'Sent to print' : "Couldn't print — please ask for help",
    );
  }

  Future<void> _showMessage(String message) => showThemedDialog<void>(
    context,
    title: message,
    buttons: (context) => [
      ThemedButton(
        label: 'OK',
        size: ThemedButtonSize.compact,
        onPressed: () => Navigator.of(context).pop(),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: DesignCanvas(
        background: ThemeArt.of(context).screensBackground,
        child: Stack(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(60, 20, 60, 20),
              child: Column(
                children: [
                  Text(
                    'Your photo is ready to be printed!',
                    style: AppPalette.of(context).text.title,
                  ),
                  const SizedBox(height: 20),
                  Expanded(child: _panel()),
                  const SizedBox(height: 30),
                  StartOverBar(
                    // Not while printing: its popup would stay open over
                    // the share screen.
                    onStartOver: _printing ? null : widget.onStartOver,
                    child: _buttons(),
                  ),
                ],
              ),
            ),
            if (_typing) Positioned.fill(child: _nameEntry()),
            if (_sheet case final sheet? when _closeUp)
              Positioned.fill(
                child: SheetCloseUp(
                  image: sheet,
                  leftHalf: !widget.previewFull,
                  onClose: () => setState(() => _closeUp = false),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// The preview beside the stepper and the name box.
  Widget _panel() {
    final caption = ThemeArt.of(context).stepperLabel;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // As tall as the panel; wide enough for every shape (half of
        // 1800×1200 is the widest for its height).
        SizedBox(width: 600, child: _strip()),
        const SizedBox(width: 60),
        // The stepper and the name box, scaled up together.
        SizedBox(
          width: 570,
          child: FittedBox(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                StepSelector(
                  value: _prints,
                  min: 1,
                  max: PrintScreen.maxPrints,
                  step: 1,
                  label: caption.isEmpty ? null : caption,
                  onChanged: (value) => setState(() => _prints = value),
                ),
                const SizedBox(height: 50),
                _nameBox(),
              ],
            ),
          ),
        ),
      ],
    );
  }

  void _setName(String name) {
    setState(() => _name = name);
    widget.onNameChanged?.call(name);
  }

  /// "Your name" + a box showing it; tap to open the keyboard.
  Widget _nameBox() {
    final palette = AppPalette.of(context);
    return Column(
      children: [
        Text('Your name', style: palette.text.label),
        const SizedBox(height: 10),
        GestureDetector(
          key: const Key('name-box'),
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => _typing = true),
          child: Container(
            width: 440,
            height: 100,
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(
              color: const Color(0xFFF5F5F5),
              border: Border.all(color: palette.red, width: 2),
              borderRadius: BorderRadius.circular(10),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                _hasName ? _name : 'Tap to type',
                style: _hasName
                    ? palette.text.stepperValue
                    : palette.text.label.copyWith(color: Colors.black38),
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// The keyboard over the whole screen, with the name as it's typed.
  Widget _nameEntry() {
    final palette = AppPalette.of(context);
    return ColoredBox(
      key: const Key('name-entry'),
      color: Colors.black54,
      child: Center(
        child: Container(
          padding: const EdgeInsets.fromLTRB(40, 30, 40, 30),
          decoration: BoxDecoration(
            color: palette.background,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: palette.gold, width: 3),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Type your name', style: palette.text.button),
              const SizedBox(height: 20),
              Container(
                width: 800,
                height: 90,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: const Color(0xFFF5F5F5),
                  border: Border.all(color: palette.red, width: 2),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '$_name|',
                  key: const Key('name-typed'),
                  style: palette.text.stepperValue.copyWith(fontSize: 48),
                ),
              ),
              const SizedBox(height: 30),
              NameKeyboard(
                onKey: (key) => _setName(typeNameKey(_name, key)),
                onDone: _hasName
                    ? () => setState(() {
                        _typing = false;
                        _setName(_name.trim());
                      })
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Left half of the sheet — one guest strip, as it looks after cutting —
  /// or the whole sheet when [PrintScreen.previewFull].
  Widget _strip() {
    final sheet = _sheet;
    if (sheet == null) {
      return Center(
        child: _failed
            ? Text(
                "Couldn't make your photo — please go back and try again",
                textAlign: TextAlign.center,
                style: AppPalette.of(context).text.label
                    .copyWith(color: Colors.black45),
              )
            : CircularProgressIndicator(color: AppPalette.of(context).gold),
      );
    }
    void openCloseUp() => setState(() => _closeUp = true);
    if (widget.previewFull) {
      return CloseUpPreview(
        aspectRatio: sheet.width / sheet.height,
        onTap: openCloseUp,
        child: RawImage(
          key: const Key('print-preview'),
          image: sheet,
          fit: BoxFit.contain,
          filterQuality: FilterQuality.medium,
        ),
      );
    }
    return CloseUpPreview(
      aspectRatio: sheet.width / 2 / sheet.height,
      onTap: openCloseUp,
      child: FittedBox(
        key: const Key('print-preview'),
        child: SizedBox(
          width: sheet.width / 2,
          height: sheet.height.toDouble(),
          child: ClipRect(
            child: OverflowBox(
              alignment: Alignment.centerLeft,
              maxWidth: sheet.width.toDouble(),
              child: RawImage(
                image: sheet,
                width: sheet.width.toDouble(),
                height: sheet.height.toDouble(),
                filterQuality: FilterQuality.medium,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buttons() {
    // At the right, clear of Start Over; shrinks only for a wide font.
    return Padding(
      padding: const EdgeInsets.only(left: StartOverBar.reservedWidth),
      child: SizedBox(
        width: double.infinity,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerRight,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ThemedButton(
                label: 'Back to Templates',
                back: true,
                onPressed: widget.onBack,
              ),
              const SizedBox(width: 20),
              ThemedButton(
                // Says why it's disabled until there is a name.
                label: _printing
                    ? 'Waiting for printer...'
                    : _hasName
                    ? 'Print Photo'
                    : 'Type your name to print',
                onPressed: _sheet != null && !_printing && _hasName
                    ? _print
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
