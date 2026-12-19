import 'dart:io';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../config/photo_filters.dart';
import '../config/templates.dart';
import '../theme/app_palette.dart';
import '../widgets/design_canvas.dart';
import '../widgets/selectable_image.dart';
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
/// - photos in a grid of 300×225 tiles, tap to toggle (gold border);
/// - 2 selected → horizontal frames, 4 → vertical; first frame by default;
/// - a "Choose a template" title, like the other screens' titles;
/// - under the photos, a hint built from the catalog's photo counts
///   ("Select 2 or all 4 photos", or "Select the print order of the 4
///   photos" when only one count exists);
/// - frame swatches with "Select a template here" under them;
/// - preview 480×640 (strip or whole sheet); Next only when it's ready.
///
/// Differences: the preview stays in memory (Python wrote
/// `preview_strip_*.png` only to hand it to the print screen); swatches are
/// dimmed while the count isn't 2 or 4; a newer tap supersedes a preview
/// still being built.
/// The selection screen's hint for the catalog's photo [counts]:
/// - one count n → "Select the print order of the n photos";
/// - several → "Select 2 or all 4 photos" (the last is "all").
String selectionHint(List<int> counts) {
  if (counts.isEmpty) return 'Select your photos';
  if (counts.length == 1) {
    final n = counts.single;
    return n == 1
        ? 'Select your photo'
        : 'Select the print order of the $n photos';
  }
  final rest = counts.sublist(0, counts.length - 1).join(', ');
  return 'Select $rest or all ${counts.last} photos';
}

class SelectionScreen extends StatefulWidget {
  /// The screen's title, above everything.
  static const title = 'Choose a template';

  /// Under the frame swatches.
  static const templateHint = 'Select a template here';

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

  /// "Select 2 or all 4 photos", or with a single count n, "Select the
  /// print order of the n photos" (tap order = slot order).
  String get _hint => selectionHint(widget.catalog.selectionCounts);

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

  void _togglePhoto(String path) {
    setState(() {
      if (!_selected.remove(path)) _selected.add(path);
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
    return Scaffold(
      body: DesignCanvas(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(60, 40, 60, 30),
          child: Column(
            children: [
              Text(
                SelectionScreen.title,
                style: AppPalette.of(context).text.heading
                    .copyWith(fontSize: 40),
              ),
              const SizedBox(height: 20),
              Expanded(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const SizedBox(width: 200),
                    _previewPanel(),
                    const SizedBox(width: 200),
                    Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        _photoGrid(),
                        const SizedBox(height: 24),
                        // Shrinks only if a wide (pack) font wouldn't fit
                        // beside the preview.
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 900),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              _hint,
                              textAlign: TextAlign.center,
                              style: AppPalette.of(context).text.heading
                                  .copyWith(fontSize: 32),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              SizedBox(height: 170, child: _bottomBar()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _previewPanel() {
    final preview = _preview;
    final Widget content;
    if (preview != null) {
      content = RawImage(
        image: preview,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.medium,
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
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        // Same size as the hints; only the title is bigger.
        Text(
          'Preview',
          style: AppPalette.of(context).text.heading.copyWith(fontSize: 32),
        ),
        const SizedBox(height: 10),
        SizedBox(width: 480, height: 640, child: content),
      ],
    );
  }

  Widget _photoGrid() {
    final imageFor = widget.imageFor ?? (path) => FileImage(File(path));
    return SizedBox(
      width: 300 * 2 + 30,
      child: Wrap(
        spacing: 30,
        runSpacing: 30,
        children: [
          for (final path in widget.photoPaths)
            SelectableImage(
              key: ValueKey(path),
              image: imageFor(path),
              selected: _selected.contains(path),
              look: widget.look,
              onTap: () => _togglePhoto(path),
            ),
        ],
      ),
    );
  }

  Widget _bottomBar() {
    final frames = _swatchFrames;
    return Row(
      children: [
        Expanded(
          flex: 2,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Opacity(
                opacity: _valid ? 1 : 0.4,
                child: IgnorePointer(
                  ignoring: !_valid,
                  child: Wrap(
                    spacing: 20,
                    children: [
                      for (final t in frames)
                        FrameSwatch(
                          key: ValueKey(t.asset),
                          swatch: t.swatchAsset,
                          fallbackColor: t.colour,
                          selected: _valid && t == _template,
                          onTap: () => _chooseFrame(t),
                          semanticLabel: t.designNumber > 0
                              ? 'Frame ${t.designNumber}'
                              : 'Frame ${t.name}',
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                SelectionScreen.templateHint,
                style: AppPalette.of(context).text.heading
                    .copyWith(fontSize: 32),
              ),
            ],
          ),
        ),
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget.onBack != null) ...[
                    ThemedButton(
                      label: 'Back',
                      size: ThemedButtonSize.compact,
                      onPressed: _back,
                    ),
                    const SizedBox(width: 14),
                  ],
                  ThemedButton(
                    label: 'Start Over',
                    size: ThemedButtonSize.compact,
                    onPressed: widget.onStartOver,
                  ),
                ],
              ),
              const SizedBox(height: 14),
              ThemedButton(
                label: 'Next',
                size: ThemedButtonSize.compact,
                onPressed: _preview != null && !_building ? _next : null,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
