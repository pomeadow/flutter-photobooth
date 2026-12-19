import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_palette.dart';

/// A 6-digit PIN pad (step 26): dots for the digits typed (never the digits
/// themselves), a 3×4 keypad (1–9, Cancel, 0, ⌫) and a message line.
/// Number keys, Backspace and Escape work too.
///
/// When the 6th digit is typed, [onSubmit] gets the PIN. It returns an error
/// message to show (the pad clears for another try), or null when done.
class PinPad extends StatefulWidget {
  const PinPad({
    super.key,
    required this.title,
    required this.onSubmit,
    required this.onCancel,
    this.length = 6,
  });

  final String title;
  final FutureOr<String?> Function(String pin) onSubmit;
  final VoidCallback onCancel;
  final int length;

  @override
  State<PinPad> createState() => _PinPadState();
}

class _PinPadState extends State<PinPad> {
  String _pin = '';
  String? _message;
  bool _checking = false;
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.requestFocus();
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  Future<void> _digit(String d) async {
    if (_checking || _pin.length >= widget.length) return;
    setState(() {
      _pin += d;
      _message = null;
    });
    if (_pin.length < widget.length) return;

    setState(() => _checking = true);
    final error = await widget.onSubmit(_pin);
    if (!mounted) return;
    setState(() {
      _checking = false;
      _pin = '';
      _message = error;
    });
  }

  void _backspace() {
    if (_checking || _pin.isEmpty) return;
    setState(() => _pin = _pin.substring(0, _pin.length - 1));
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final char = event.character;
    if (char != null && RegExp(r'^\d$').hasMatch(char)) {
      _digit(char);
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.backspace) {
      _backspace();
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      widget.onCancel();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    // Always the built-in font: a pack font must never make the PIN
    // unreadable (the colours still follow the theme).
    final palette = AppPalette.of(context).withFont(null);
    return Focus(
      focusNode: _focus,
      onKeyEvent: _onKey,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            widget.title,
            style: palette.text.heading.copyWith(
              fontSize: 32,
              color: palette.red,
            ),
          ),
          const SizedBox(height: 24),
          Semantics(
            label: '${_pin.length} of ${widget.length} digits',
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < widget.length; i++)
                  Container(
                    key: Key('pin-dot-$i'),
                    width: 24,
                    height: 24,
                    margin: const EdgeInsets.symmetric(horizontal: 8),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: i < _pin.length ? palette.red : null,
                      border: Border.all(color: palette.red, width: 3),
                    ),
                  ),
              ],
            ),
          ),
          SizedBox(
            height: 56,
            child: Center(
              child: Text(
                _message ?? '',
                key: const Key('pin-message'),
                textAlign: TextAlign.center,
                style: palette.text.label.copyWith(
                  fontSize: 22,
                  color: palette.red,
                ),
              ),
            ),
          ),
          for (final row in const [
            ['1', '2', '3'],
            ['4', '5', '6'],
            ['7', '8', '9'],
            ['cancel', '0', 'back'],
          ])
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [for (final key in row) _key(key, palette)],
            ),
        ],
      ),
    );
  }

  Widget _key(String key, AppPalette palette) {
    final (Widget label, VoidCallback onTap, String semantics) = switch (key) {
      'cancel' => (
        Text('Cancel', style: palette.text.button.copyWith(fontSize: 22)),
        widget.onCancel,
        'Cancel',
      ),
      'back' => (
        Icon(Icons.backspace_outlined, color: palette.gold, size: 36),
        _backspace,
        'Delete',
      ),
      _ => (
        Text(key, style: palette.text.button.copyWith(fontSize: 40)),
        () => _digit(key),
        key,
      ),
    };
    return Padding(
      padding: const EdgeInsets.all(8),
      child: Semantics(
        button: true,
        label: semantics,
        excludeSemantics: true,
        child: Material(
          color: palette.red,
          shape: CircleBorder(side: BorderSide(color: palette.gold, width: 3)),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: _checking ? null : onTap,
            child: SizedBox(width: 96, height: 96, child: Center(child: label)),
          ),
        ),
      ),
    );
  }
}

/// Shows a [PinPad] in a dialog. Completes with true once [onSubmit]
/// accepted a PIN (returned null), false if cancelled.
///
/// Always in the built-in colours ([AppPalette.christmas]) and font, like the
/// admin screen it guards, so a theme pack can't make it hard to use.
Future<bool> showPinPad(
  BuildContext context, {
  required String title,
  required FutureOr<String?> Function(String pin) onSubmit,
}) async {
  final result = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (context) {
      const palette = AppPalette.christmas;
      return PaletteScope(
        palette: palette,
        child: Dialog(
          backgroundColor: palette.background,
          shape: RoundedRectangleBorder(
            side: BorderSide(color: palette.gold, width: 3),
            borderRadius: const BorderRadius.all(Radius.circular(20)),
          ),
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: PinPad(
              title: title,
              onCancel: () => Navigator.of(context).pop(false),
              onSubmit: (pin) async {
                final error = await onSubmit(pin);
                if (error == null && context.mounted) {
                  Navigator.of(context).pop(true);
                }
                return error;
              },
            ),
          ),
        ),
      );
    },
  );
  return result ?? false;
}
