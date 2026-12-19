import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../config/photo_filters.dart';
import '../theme/app_palette.dart';
import '../widgets/design_canvas.dart';
import '../widgets/photo_look.dart';
import '../widgets/themed_button.dart';

/// Pick a colour look for every photo (step 27). New — py-photobooth had no
/// filters.
///
/// Sits between the camera and the selection screen, so the shell can make
/// the GIF with the chosen look while the guest picks photos and a frame.
///
/// Layout: "Pick your look" over the session's photos (2×2, each shown
/// through the current look; instant, no compositing), then a row of look
/// tiles (the first photo through each look; gold ring = chosen) and Start
/// Over / Next.
class FilterScreen extends StatefulWidget {
  const FilterScreen({
    super.key,
    required this.photoPaths,
    required this.onNext,
    required this.onStartOver,
    this.initial = PhotoFilter.original,
    this.filters,
    this.imageFor,
  });

  /// This session's photos, oldest first.
  final List<String> photoPaths;
  final ValueChanged<PhotoFilter> onNext;
  final VoidCallback onStartOver;

  /// The look selected on entry (the guest's earlier pick on coming back).
  final PhotoFilter initial;

  /// Looks to offer; [PhotoFilter.presets] when null.
  final List<PhotoFilter>? filters;

  /// Image provider per path (tests inject memory images).
  final ImageProvider Function(String path)? imageFor;

  @override
  State<FilterScreen> createState() => _FilterScreenState();
}

class _FilterScreenState extends State<FilterScreen> {
  late PhotoFilter _filter = widget.initial;

  /// Decode width for every photo here: one size, so the grid and the tiles
  /// share one decoded image per photo.
  static const _decodeWidth = 640;

  List<PhotoFilter> get _filters => widget.filters ?? PhotoFilter.presets;

  ImageProvider _image(String path) => ResizeImage(
    (widget.imageFor ?? (p) => FileImage(File(p)))(path),
    width: _decodeWidth,
    policy: ResizeImagePolicy.fit,
  );

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Scaffold(
      body: DesignCanvas(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(60, 40, 60, 30),
          child: Column(
            children: [
              Text(
                'Pick your look',
                style: palette.text.heading.copyWith(fontSize: 40),
              ),
              const SizedBox(height: 20),
              Expanded(child: _photoGrid()),
              const SizedBox(height: 20),
              SizedBox(height: 200, child: _bottomBar()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _photoGrid() {
    const tileW = 560.0, tileH = 315.0; // 16:9, like the camera
    return Center(
      child: SizedBox(
        width: tileW * 2 + 20,
        child: Wrap(
          spacing: 20,
          runSpacing: 20,
          alignment: WrapAlignment.center,
          children: [
            for (final path in widget.photoPaths)
              SizedBox(
                key: ValueKey('look-photo-$path'),
                width: tileW,
                height: tileH,
                child: PhotoLook(
                  filter: _filter,
                  child: Image(
                    image: _image(path),
                    fit: BoxFit.contain,
                    filterQuality: FilterQuality.medium,
                    gaplessPlayback: true,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _bottomBar() {
    return Row(
      children: [
        Expanded(
          flex: 3,
          child: Center(
            child: Wrap(
              spacing: 16,
              children: [
                for (final f in _filters)
                  _LookTile(
                    key: ValueKey('look-${f.id}'),
                    filter: f,
                    selected: f == _filter,
                    onTap: () => setState(() => _filter = f),
                    child: widget.photoPaths.isEmpty
                        ? const SizedBox.shrink()
                        : PhotoLook(
                            filter: f,
                            child: Image(
                              image: _image(widget.photoPaths.first),
                              fit: BoxFit.cover,
                              filterQuality: FilterQuality.medium,
                              gaplessPlayback: true,
                            ),
                          ),
                  ),
              ],
            ),
          ),
        ),
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              ThemedButton(
                label: 'Start Over',
                size: ThemedButtonSize.compact,
                onPressed: widget.onStartOver,
              ),
              const SizedBox(height: 14),
              ThemedButton(
                label: 'Next',
                size: ThemedButtonSize.compact,
                onPressed: () => widget.onNext(_filter),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// One look: a small photo through the look with its name underneath; a
/// 5 px gold ring when chosen (drawn over the photo, so nothing shifts).
class _LookTile extends StatelessWidget {
  const _LookTile({
    super.key,
    required this.filter,
    required this.selected,
    required this.onTap,
    required this.child,
  });

  static const double width = 150, height = 112;

  final PhotoFilter filter;
  final bool selected;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Semantics(
      button: true,
      selected: selected,
      label: 'Look ${filter.label}',
      excludeSemantics: true,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: SizedBox(
            width: width,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: width,
                  height: height,
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    color: Colors.black12,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  foregroundDecoration: selected
                      ? BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: palette.gold, width: 5),
                        )
                      : null,
                  child: child,
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: width,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      filter.label,
                      maxLines: 1,
                      style: palette.text.label.copyWith(
                        fontSize: 22,
                        color: selected ? palette.red : palette.gold,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
