import 'package:material_ui/material_ui.dart';

import '../theme/app_palette.dart';
import 'pressable.dart';

/// Longest guest name the keyboard accepts.
const int maxNameLength = 20;

/// [current] after pressing [key]: a letter, `' '`, `'-'` or `'⌫'`.
///
/// Names come out in title case ("Mary-Jane Tan"): a letter after the
/// start, a space or a hyphen is upper case, others lower case. No leading
/// or double spaces/hyphens, and at most [maxLength] characters.
String typeNameKey(
  String current,
  String key, {
  int maxLength = maxNameLength,
}) {
  if (key == '⌫') {
    return current.isEmpty ? current : current.substring(0, current.length - 1);
  }
  if (current.length >= maxLength) return current;
  final last = current.isEmpty ? null : current[current.length - 1];
  final afterBreak = last == null || last == ' ' || last == '-';
  if (key == ' ' || key == '-') {
    return afterBreak ? current : current + key;
  }
  return current + (afterBreak ? key.toUpperCase() : key.toLowerCase());
}

/// A big on-screen A–Z keyboard for the guest's name (kiosk touchscreens
/// don't reliably show the system keyboard). Built for the 1920×1080 design
/// canvas: keys are 120×100.
///
/// Every key reports through [onKey] (`'A'`…`'Z'`, `' '`, `'-'`, `'⌫'`);
/// [onDone] is null to disable Done.
class NameKeyboard extends StatelessWidget {
  const NameKeyboard({super.key, required this.onKey, required this.onDone});

  final ValueChanged<String> onKey;
  final VoidCallback? onDone;

  static const _rows = ['QWERTYUIOP', 'ASDFGHJKL', 'ZXCVBNM'];
  static const double keyWidth = 120, keyHeight = 100, gap = 12;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (i, row) in _rows.indexed) ...[
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final letter in row.split('')) _key(letter, letter),
              if (i == 2) ...[
                _key('-', '-'),
                _key('⌫', 'backspace', width: keyWidth * 1.6),
              ],
            ],
          ),
          const SizedBox(height: gap),
        ],
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _key(' ', 'space', label: 'Space', width: keyWidth * 6),
            _Key(
              key: const Key('key-done'),
              label: 'Done',
              width: keyWidth * 2.4,
              onTap: onDone,
            ),
          ],
        ),
      ],
    );
  }

  Widget _key(String value, String id, {String? label, double? width}) => _Key(
    key: Key('key-$id'),
    label: label ?? value,
    width: width ?? keyWidth,
    onTap: () => onKey(value),
  );
}

class _Key extends StatelessWidget {
  const _Key({
    super.key,
    required this.label,
    required this.width,
    required this.onTap,
  });

  final String label;
  final double width;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: NameKeyboard.gap / 2),
      child: Pressable(
        label: label,
        onTap: onTap,
        builder: (context, state) => Container(
          width: width,
          height: NameKeyboard.keyHeight,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: state.pressed ? palette.redPressed : palette.red,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: palette.gold, width: 3),
          ),
          child: Text(label, style: palette.text.button),
        ),
      ),
    );
  }
}
