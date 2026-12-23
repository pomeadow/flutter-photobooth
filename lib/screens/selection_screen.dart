import 'dart:io';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../config/photo_filters.dart';
import '../services/sound_service.dart';
import '../config/templates.dart';
import '../theme/app_palette.dart';
import '../theme/theme_art.dart';
import '../widgets/button_sound_scope.dart';
import '../widgets/design_canvas.dart';
import '../widgets/pressable.dart';
import '../widgets/selectable_image.dart';
import '../widgets/sheet_close_up.dart';
import '../widgets/start_over_bar.dart';
import '../widgets/themed_button.dart';

/// What the guest chose: photos in tap order and the frame.
class Selection {
  const Selection({required this.photos, required this.template});

  /// Paths in the order tapped — slot `i` gets `photos[i % length]`.
  final List<String> photos;
  final FrameTemplate template;
}

/// Builds the preview for a selection: the left half of the composite (one
/// strip), or the whole sheet for frames with `FrameLayout.previewFull`.
/// The caller owns the returned image.
typedef PreviewBuilder = Future<ui.Image> Function(
  FrameTemplate template,
  List<String> photos,
);

/// Pick 2 or 4 photos and a frame; shows a live preview strip.
///
/// Port of py-photobooth `ui/selection_screen.py`:
/// - photos in a grid of 560×315 tiles (Python: 300×225), tap to toggle (gold border);
/// - 2 selected → horizontal frames, 4 → vertical; first frame by default;
/// - a "Choose a template" title, like the other screens' titles;
/// - under the photos, a hint built from the catalog's photo counts
///   ("Select 2 or all 4 photos", or "Select the print order of the 4
///   photos" when only one count exists);
/// - frame swatches with "Select a template here" under them;
/// - a big preview (strip or whole sheet), tapped for a close-up
///   ([SheetCloseUp]); Next only when it's ready.
///
/// Differences: the preview stays in memory (Python wrote
/// `preview_strip_*.png` only to hand it to the print screen); swatches are
/// dimmed while the count isn't 2 or 4; a newer tap supersedes a preview
/// still being built.
/// The selection screen's hint for the catalog's photo [counts]:
/// - every template takes the same number n → "Select to rearrange the order
///   of the n photos" (with a Select all button beside it);
/// - templates take different numbers → "Select 2 or all 4 photos" (the last
///   is "all").
String selectionHint(List<int> counts) {
  if (counts.isEmpty) return '① Select your photos';
  if (counts.length == 1) {
    final n = counts.single;
    return n == 1
        ? '① Select your photo'
        : '① Select to rearrange the order of the $n photos';
  }
  final rest = counts.sublist(0, counts.length - 1).join(', ');
  return '① Select $rest or all ${counts.last} photos';
}

class SelectionScreen extends StatefulWidget {
  /// The screen's title, above everything.
  static const title = 'Choose a template';

  /// Selects every photo in the order taken (only when every template takes
  /// the same number of photos).
  static const selectAllLabel = 'Select all';

  /// Under the frame swatches.
  static const templateHint = '② Select a template here';

  /// The right column: the preview with the frame swatches under it (step ②).
  /// The photos (step ①) fill the left side; the buttons have their own row
  /// below, from the photos' left edge to the preview's right edge.
  static const previewWidth = 560.0;

  /// One photo tile: 16:9, like the cameras.
  static const photoSize = Size(560, 315);

  const SelectionScreen({
    super.key,
    required this.photoPaths,
    required this.catalog,
    required this.buildPreview,
    required this.onNext,
    required this.onStartOver,
    this.imageFor,
    this.initialSelection,
    this.onBack,
    this.look = PhotoFilter.original,
  });

  /// This session's photos, oldest first.
  final List<String> photoPaths;
  final TemplateCatalog catalog;
  final PreviewBuilder buildPreview;
  final ValueChanged<Selection> onNext;
  final VoidCallback onStartOver;

  /// Back to the Look screen (step 27), with the current picks (null while
  /// the count isn't valid) so they can be restored. Null = no Back button.
  final ValueChanged<Selection?>? onBack;

  /// The guest's colour look (step 27), shown on the photo tiles too (the
  /// preview gets it from [buildPreview]).
  final PhotoFilter look;

  /// Thumbnail provider per path (tests inject memory images).
  final ImageProvider Function(String path)? imageFor;

  /// Restores the guest's picks when coming back from the print screen
  /// (Python's selection screen kept them because it was never rebuilt).
  final Selection? initialSelection;

  @override
  State<SelectionScreen> createState() => _SelectionScreenState();
}

class _SelectionScreenState extends State<SelectionScreen> {
  final List<String> _selected = [];
  FrameTemplate? _template;
  ui.Image? _preview;
  bool _building = false;
  bool _failed = false;

  /// The close-up of [_preview] is open.
  bool _closeUp = false;
  int _request = 0;

  List<FrameTemplate> get _frames =>
      widget.catalog.forSelectionCount(_selected.length);

  /// Frames shown in the swatch row: the current count's family, or the
  /// smallest count's family (dimmed) while the count is invalid — the
  /// 2-photo family, as in Python, when it exists.
  List<FrameTemplate> get _swatchFrames {
    final frames = _frames;
    if (frames.isNotEmpty) return frames;
    final counts = widget.catalog.selectionCounts;
    return counts.isEmpty
        ? const []
        : widget.catalog.forSelectionCount(counts.first);
  }

  /// "Select 2 or all 4 photos", or, when every template takes the same
  /// number n, "Select to rearrange the order of the n photos" (tap order =
  /// slot order).
  String get _hint => selectionHint(widget.catalog.selectionCounts);

  /// When every template takes the same number n (> 1) and there are at
  /// least n photos: the first n photos, in the order taken, for Select all.
  /// Else null (no button).
  List<String>? get _selectAll {
    final counts = widget.catalog.selectionCounts;
    if (counts.length != 1 || counts.single < 2) return null;
    final n = counts.single;
    return widget.photoPaths.length < n
        ? null
        : widget.photoPaths.take(n).toList();
  }

  bool get _valid => _frames.isNotEmpty;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialSelection;
    if (initial != null) {
      _selected.addAll(initial.photos.where(widget.photoPaths.contains));
      if (_frames.contains(initial.template)) _template = initial.template;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _refreshPreview();
      });
    }
  }

  @override
  void dispose() {
    _request++;
    _preview?.dispose();
    super.dispose();
  }

  void _togglePhoto(String path) => _changeSelection(() {
    if (!_selected.remove(path)) _selected.add(path);
  });

  /// Selects [photos] in that order (Select all), replacing the picks.
  void _selectPhotos(List<String> photos) => _changeSelection(
    () => _selected
      ..clear()
      ..addAll(photos),
  );

  void _changeSelection(VoidCallback change) {
    setState(() {
      change();
      final frames = _frames;
      if (frames.isEmpty) {
        _template = null;
      } else if (_template == null || !frames.contains(_template)) {
        _template = frames.first; // default frame for this count
      }
    });
    _refreshPreview();
  }

  void _chooseFrame(FrameTemplate template) {
    if (!_valid || template == _template) return;
    setState(() => _template = template);
    _refreshPreview();
  }

  Future<void> _refreshPreview() async {
    final request = ++_request;
    final template = _template;
    _setPreview(null);
    if (template == null) {
      setState(() {
        _building = false;
        _failed = false;
      });
      return;
    }
    setState(() {
      _building = true;
      _failed = false;
    });
    try {
      final image = await widget.buildPreview(template, List.of(_selected));
      if (!mounted || request != _request) {
        image.dispose(); // superseded by a newer tap
        return;
      }
      setState(() {
        _setPreview(image);
        _building = false;
      });
    } catch (error) {
      debugPrint('SelectionScreen: preview failed: $error');
      if (!mounted || request != _request) return;
      setState(() {
        _building = false;
        _failed = true;
      });
    }
  }

  void _setPreview(ui.Image? image) {
    _preview?.dispose();
    _preview = image;
  }

  void _back() {
    final template = _template;
    widget.onBack!(
      template == null
          ? null
          : Selection(photos: List.of(_selected), template: template),
    );
  }

  void _next() {
    final template = _template;
    if (template == null || _preview == null) return;
    widget.onNext(Selection(photos: List.of(_selected), template: template));
  }

  @override
  Widget build(BuildContext context) {
    final text = AppPalette.of(context).text;
    return Scaffold(
      body: DesignCanvas(
        background: ThemeArt.of(context).screensBackground,
        child: Stack(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(60, 20, 60, 20),
              child: Column(
                children: [
                  Text(SelectionScreen.title, style: text.title),
                  const SizedBox(height: 16),
                  Expanded(
                    child: Row(
                      children: [
                        Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            _photoGrid(),
                            const SizedBox(height: 20),
                            // Centred under the photos; shrinks only if a wide
                            // (pack) font wouldn't fit.
                            SizedBox(
                              width: _gridWidth,
                              height: _hintHeight,
                              child: _hintRow(text),
                            ),
                          ],
                        ),
                        const Spacer(),
                        SizedBox(
                          width: SelectionScreen.previewWidth,
                          child: _previewPanel(),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  StartOverBar(
                    onStartOver: widget.onStartOver,
                    child: _buttons(),
                  ),
                ],
              ),
            ),
            if (_preview case final preview? when _closeUp)
              Positioned.fill(
                child: SheetCloseUp(
                  image: preview,
                  onClose: () => setState(() => _closeUp = false),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _previewPanel() {
    final preview = _preview;
    final Widget content;
    if (preview != null) {
      content = CloseUpPreview(
        aspectRatio: preview.width / preview.height,
        onTap: () => setState(() => _closeUp = true),
        child: RawImage(
          image: preview,
          fit: BoxFit.contain,
          filterQuality: FilterQuality.medium,
        ),
      );
    } else if (_building) {
      content = Center(
        child: CircularProgressIndicator(color: AppPalette.of(context).gold),
      );
    } else {
      content = Center(
        child: Text(
          _failed ? "Couldn't make the preview" : 'Pick your photos',
          textAlign: TextAlign.center,
          style: AppPalette.of(context).text.label
              .copyWith(color: Colors.black38),
        ),
      );
    }
    final heading = AppPalette.of(context).text.heading;
    return Column(
      children: [
        // Same size as the hints; only the title is bigger.
        Text('Preview', style: heading),
        const SizedBox(height: 8),
        Expanded(
          child: SizedBox(
            key: const Key('selection-preview'),
            width: SelectionScreen.previewWidth,
            child: content,
          ),
        ),
        const SizedBox(height: 14),
        _swatches(),
        const SizedBox(height: 8),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(SelectionScreen.templateHint, style: heading),
        ),
      ],
    );
  }

  static const _photoGap = 20.0;
  static final _gridWidth = SelectionScreen.photoSize.width * 2 + _photoGap;

  /// The line under the photos: the hint, and Select all (when there is one)
  /// at the right end.
  static const _hintHeight = 80.0;

  Widget _hintRow(AppPaletteText text) {
    final hint = FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(_hint, style: text.heading),
    );
    final all = _selectAll;
    if (all == null) return Center(child: hint);
    final done = _sameOrder(_selected, all);
    return Row(
      children: [
        Expanded(
          child: Align(alignment: Alignment.centerLeft, child: hint),
        ),
        const SizedBox(width: 16),
        _SelectAllButton(
          key: const Key('select-all'),
          // Already all picked in the order taken: nothing to do.
          onTap: done ? null : () => _selectPhotos(all),
        ),
      ],
    );
  }

  static bool _sameOrder(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  Widget _photoGrid() {
    final imageFor = widget.imageFor ?? (path) => FileImage(File(path));
    return SizedBox(
      width: _gridWidth,
      child: Wrap(
        spacing: _photoGap,
        runSpacing: _photoGap,
        children: [
          for (final path in widget.photoPaths)
            SelectableImage(
              key: ValueKey(path),
              image: imageFor(path),
              width: SelectionScreen.photoSize.width,
              height: SelectionScreen.photoSize.height,
              decodeWidth: 960,
              selected: _selected.contains(path),
              look: widget.look,
              onTap: () => _togglePhoto(path),
            ),
        ],
      ),
    );
  }

  /// Template circle size: 70 on 16:9, growing with the canvas height to
  /// 120 by the iPad's shape (2388×1668), ~93 on a 16:10 MacBook.
  static double _swatchSize(BuildContext context) =>
      (70 + (DesignCanvas.tallness(context) - 1) * 210).clamp(70, 120);

  Widget _swatches() => Opacity(
    opacity: _valid ? 1 : 0.4,
    child: IgnorePointer(
      ignoring: !_valid,
      child: Wrap(
        // 7 swatches × 70 + 6 × 10 = 550: one line under the preview on
        // 16:9. Taller screens grow them (up to 120 on the iPad: 4 a line)
        // and they wrap to a second line (the preview gets shorter).
        alignment: WrapAlignment.center,
        spacing: 10,
        runSpacing: 10,
        children: [
          for (final t in _swatchFrames)
            Builder(
              // Inside the canvas, so the size sees its height.
              builder: (context) => FrameSwatch(
                key: ValueKey(t.asset),
                swatch: t.swatchAsset,
                fallbackColor: t.colour,
                diameter: _swatchSize(context),
                selected: _valid && t == _template,
                onTap: () => _chooseFrame(t),
                semanticLabel: t.designNumber > 0
                    ? 'Frame ${t.designNumber}'
                    : 'Frame ${t.name}',
              ),
            ),
        ],
      ),
    ),
  );

  Widget _buttons() => Row(
    mainAxisAlignment: MainAxisAlignment.end,
    children: [
      if (widget.onBack != null) ...[
        ThemedButton(label: 'Back to Looks', back: true, onPressed: _back),
        const SizedBox(width: 20),
      ],
      ThemedButton(
        label: 'Next: Print',
        onPressed: _preview != null && !_building ? _next : null,
      ),
    ],
  );
}

/// Select all as an icon: a square in the forward button's colours (never
/// the theme's button picture) with the "select all photos" icon. Screen
/// readers say [SelectionScreen.selectAllLabel]. Plays the select sound.
class _SelectAllButton extends StatelessWidget {
  const _SelectAllButton({super.key, required this.onTap});

  final VoidCallback? onTap;

  static const size = 72.0;

  @override
  Widget build(BuildContext context) {
    final c = AppPalette.of(context).forwardButton;
    final onTap = this.onTap;
    return Pressable(
      label: SelectionScreen.selectAllLabel,
      onTap: onTap == null
          ? null
          : () {
              ButtonSoundScope.play(context, ButtonSound.select);
              onTap();
            },
      builder: (context, state) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: state.pressed
              ? c.pressed
              : state.hovered
              ? c.hover
              : c.fill,
          border: Border.all(color: c.border, width: 3),
          borderRadius: const BorderRadius.all(Radius.circular(10)),
        ),
        child: Icon(Icons.library_add_check, size: 44, color: c.text),
      ),
    );
  }
}
