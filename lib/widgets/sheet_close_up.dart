import 'dart:ui' as ui;

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:material_ui/material_ui.dart';

import '../theme/app_palette.dart';
import 'themed_button.dart';

/// A preview with a magnifying glass on its corner; a tap calls [onTap], which
/// should open a [SheetCloseUp].
class CloseUpPreview extends StatelessWidget {
  const CloseUpPreview({
    super.key,
    required this.aspectRatio,
    required this.onTap,
    required this.child,
  });

  /// The picture's, which [child] shows contained and centred in its box.
  final double aspectRatio;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colours = AppPalette.of(context).forwardButton;
    return Semantics(
      button: true,
      label: 'Show the preview closer',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Stack(
          fit: StackFit.expand,
          children: [
            child,
            // On the picture's corner, not the box's.
            Center(
              child: AspectRatio(
                aspectRatio: aspectRatio,
                child: Align(
                  alignment: Alignment.bottomRight,
                  child: Container(
                    width: 64,
                    height: 64,
                    margin: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: colours.fill,
                      shape: BoxShape.circle,
                      border: Border.all(color: colours.border, width: 3),
                    ),
                    child: Icon(Icons.zoom_in, size: 40, color: colours.text),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A closer look at the preview, filling the 1920×1080 canvas: the sheet at
/// [scale] of its print size, dragged up and down when it's taller than the
/// screen. A tap anywhere (or Close) calls [onClose].
class SheetCloseUp extends StatefulWidget {
  const SheetCloseUp({
    super.key,
    required this.image,
    required this.onClose,
    this.leftHalf = false,
  });

  /// Canvas px per print px: how close it gets. At 0.75 a 1200 px wide sheet
  /// is 900 px, so it only needs dragging up and down.
  static const scale = 0.75;

  /// Not disposed here: it belongs to the screen.
  final ui.Image image;
  final VoidCallback onClose;

  /// Only the left strip of [image] (frames whose two strips are the same).
  final bool leftHalf;

  @override
  State<SheetCloseUp> createState() => _SheetCloseUpState();
}

class _SheetCloseUpState extends State<SheetCloseUp> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final image = widget.image;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onClose,
      child: ColoredBox(
        color: Colors.black87,
        child: Stack(
          children: [
            Positioned.fill(
              child: ScrollConfiguration(
                // Dragging with a mouse too, not only touch.
                behavior: const MaterialScrollBehavior().copyWith(
                  dragDevices: PointerDeviceKind.values.toSet(),
                  scrollbars: false,
                ),
                child: RawScrollbar(
                  controller: _scroll,
                  thumbVisibility: true,
                  thumbColor: AppPalette.of(context).gold,
                  thickness: 10,
                  radius: const Radius.circular(5),
                  child: Center(
                    child: SingleChildScrollView(
                      key: const Key('close-up-scroll'),
                      controller: _scroll,
                      child: Center(
                        child: RawImage(
                          key: const Key('close-up-image'),
                          image: image,
                          width:
                              image.width *
                              SheetCloseUp.scale /
                              (widget.leftHalf ? 2 : 1),
                          height: image.height * SheetCloseUp.scale,
                          fit: BoxFit.cover,
                          alignment: Alignment.centerLeft,
                          filterQuality: FilterQuality.medium,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              right: 60,
              bottom: 30,
              child: ThemedButton(
                label: 'Close',
                back: true,
                onPressed: widget.onClose,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
