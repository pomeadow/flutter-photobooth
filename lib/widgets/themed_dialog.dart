import 'package:material_ui/material_ui.dart';

import '../theme/app_palette.dart';
import 'design_canvas.dart';

/// A guest-screen popup: a [title], optional [text] and a row of
/// [buttons], in a gold-bordered panel. Returns what the buttons pop with;
/// null when the guest taps outside.
Future<T?> showThemedDialog<T>(
  BuildContext context, {
  required String title,
  String? text,
  required List<Widget> Function(BuildContext context) buttons,
}) => showDialog<T>(
  context: context,
  builder: (context) {
    final palette = AppPalette.of(context);
    // Scaled like the screen behind it (DesignCanvas), or it would look huge
    // on anything smaller than 1920×1080.
    return Center(
      child: FittedBox(
        child: SizedBox(
          width: DesignCanvas.width,
          height: DesignCanvas.height,
          child: Dialog(
            backgroundColor: palette.background,
            shape: RoundedRectangleBorder(
              side: BorderSide(color: palette.gold, width: 3),
              borderRadius: const BorderRadius.all(Radius.circular(20)),
            ),
            child: Padding(
              padding: const EdgeInsets.all(40),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: palette.text.button.copyWith(
                      color: palette.backButton.text,
                    ),
                  ),
                  if (text != null) ...[
                    const SizedBox(height: 16),
                    Text(
                      text,
                      textAlign: TextAlign.center,
                      style: palette.text.label.copyWith(color: Colors.black54),
                    ),
                  ],
                  const SizedBox(height: 30),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 20,
                    runSpacing: 16,
                    children: buttons(context),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  },
);
