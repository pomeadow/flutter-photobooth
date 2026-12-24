import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/scheduler.dart';

import 'package:material_ui/material_ui.dart';

import '../config/photo_filters.dart';
import '../services/lut_grader.dart';
import '../services/sound_service.dart';
import '../theme/app_palette.dart';
import '../theme/theme_art.dart';
import '../widgets/button_sound_scope.dart';
import '../widgets/design_canvas.dart';
import '../widgets/photo_look.dart';
import '../widgets/start_over_bar.dart';
import '../widgets/themed_button.dart';

/// Pick a colour look for every photo (step 27). New — py-photobooth had no
/// filters.
///
/// Sits between the camera and the selection screen, so the shell can make
/// the GIF with the chosen look while the guest picks photos and a frame.
///
/// Layout: "Pick your look" over the session's photos (2×2, each shown
/// through the current look; instant, no compositing) with the look tiles in
/// two columns on their right (the first photo through each look; gold ring =
/// chosen), then Start Over and Next.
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
  static const _decodeWidth = 960;

  List<PhotoFilter> get _filters => widget.filters ?? PhotoFilter.presets;

  /// Debug and profile builds: logs each look tap and every slow frame
  /// while this screen is open, to find what makes switching looks lag.
  /// `build` is the UI thread (layout, painting commands), `raster` the GPU
  /// thread (drawing: colour filters, grain blends). Debug builds have a
  /// slow `build`; `flutter run --profile` gives real numbers.
  static const _slowFrameMs = 20;

  void _logSlowFrames(List<FrameTiming> timings) {
    for (final t in timings) {
      final total = t.totalSpan.inMilliseconds;
      if (total < _slowFrameMs) continue;
      debugPrint(
        'Look screen: slow frame $total ms '
        '(build ${t.buildDuration.inMilliseconds}, '
        'raster ${t.rasterDuration.inMilliseconds})',
      );
    }
  }

  /// On the tile of the look chosen earlier, to scroll it into view.
  final _initialTile = GlobalKey();

  final _looks = ScrollController();
  bool _barVisible = false;
  Timer? _hideBar;

  void _showBar() {
    _hideBar?.cancel();
    if (!_barVisible) setState(() => _barVisible = true);
  }

  void _hideBarSoon() {
    _hideBar?.cancel();
    _hideBar = Timer(const Duration(seconds: 1), () {
      if (mounted) setState(() => _barVisible = false);
    });
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final tile = _initialTile.currentContext;
      if (tile != null) Scrollable.ensureVisible(tile, alignment: 0.5);
    });
    if (!kReleaseMode) {
      SchedulerBinding.instance.addTimingsCallback(_logSlowFrames);
    }
  }

  @override
  void dispose() {
    _hideBar?.cancel();
    _looks.dispose();
    if (!kReleaseMode) {
      SchedulerBinding.instance.removeTimingsCallback(_logSlowFrames);
    }
    super.dispose();
  }

  void _choose(PhotoFilter f) {
    if (!kReleaseMode) debugPrint('Look screen: tapped ${f.id}');
    setState(() => _filter = f);
  }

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
        background: ThemeArt.of(context).screensBackground,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(60, 20, 60, 20),
          child: Column(
            children: [
              Text('Pick your look', style: palette.text.title),
              const SizedBox(height: 20),
              Expanded(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [_photoGrid(), _lookPanel()],
                ),
              ),
              const SizedBox(height: 20),
              StartOverBar(
                onStartOver: widget.onStartOver,
                child: Align(
                  alignment: Alignment.centerRight,
                  heightFactor: 1,
                  child: ThemedButton(
                    label: 'Next: Choose Template',
                    onPressed: () => widget.onNext(_filter),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _photoGrid() {
    const tileW = 620.0, tileH = 349.0; // 16:9, like the camera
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
                    image: LutImage.of(_image(path), _filter),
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

  static const _lookGap = 14.0;

  /// Left of the tiles, for the scroll bar.
  static const _barRoom = 24.0;

  /// The look tiles in two columns. 8 looks fit; more scroll up and down, and
  /// touching them shows a scroll bar that fades a moment later.
  // A Builder so the width is read inside the canvas (DesignCanvas.tallness).
  Widget _lookPanel() => Builder(
    builder: (context) => SizedBox(
      width: _LookTile.widthIn(context) * 2 + _lookGap + _barRoom,
      child: ScrollConfiguration(
        // Dragging with a mouse too, not only touch.
        behavior: const MaterialScrollBehavior().copyWith(
          dragDevices: PointerDeviceKind.values.toSet(),
          scrollbars: false,
        ),
        child: Listener(
          onPointerDown: (_) => _showBar(),
          onPointerUp: (_) => _hideBarSoon(),
          onPointerCancel: (_) => _hideBarSoon(),
          child: RawScrollbar(
            controller: _looks,
            thumbVisibility: _barVisible,
            thumbColor: AppPalette.of(context).gold.withValues(alpha: 0.5),
            thickness: 8,
            radius: const Radius.circular(4),
            scrollbarOrientation: ScrollbarOrientation.left,
            child: Center(
              child: SingleChildScrollView(
                key: const Key('look-panel'),
                controller: _looks,
                padding: const EdgeInsets.only(left: _barRoom),
                child: Wrap(
                  spacing: _lookGap,
                  runSpacing: _lookGap,
                  children: [
                    for (final f in _filters)
                      KeyedSubtree(
                        key: f == widget.initial ? _initialTile : null,
                        child: _LookTile(
                          key: ValueKey('look-${f.id}'),
                          filter: f,
                          selected: f == _filter,
                          onTap: () => _choose(f),
                          child: widget.photoPaths.isEmpty
                              ? const SizedBox.shrink()
                              : PhotoLook(
                                  filter: f,
                                  child: Image(
                                    image: LutImage.of(
                                      _image(widget.photoPaths.first),
                                      f,
                                    ),
                                    fit: BoxFit.cover,
                                    filterQuality: FilterQuality.medium,
                                    gaplessPlayback: true,
                                  ),
                                ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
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

  /// Tile size on a 16:9 canvas; taller screens scale it up
  /// ([DesignCanvas.tallness]). The label keeps its size.
  static const double width = 180, height = 135;

  static double widthIn(BuildContext context) =>
      width * DesignCanvas.tallness(context);

  final PhotoFilter filter;
  final bool selected;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final scale = DesignCanvas.tallness(context);
    final width = _LookTile.width * scale, height = _LookTile.height * scale;
    return Semantics(
      button: true,
      selected: selected,
      label: 'Look ${filter.label}',
      excludeSemantics: true,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            ButtonSoundScope.play(context, ButtonSound.select);
            onTap();
          },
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
                // Fixed, so a pack font can't push the 8th look off screen.
                SizedBox(
                  width: width,
                  height: 30,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      filter.label,
                      maxLines: 1,
                      style: palette.text.label,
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
