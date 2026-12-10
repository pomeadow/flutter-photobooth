import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../config/slot_finder.dart';
import '../config/templates.dart';
import '../config/theme_pack.dart';
import '../services/settings_service.dart';
import '../theme/app_palette.dart';
import '../theme/theme_art.dart';
import '../widgets/pin_pad.dart';

/// Asks for the admin PIN (step 26). True once the right PIN was typed;
/// false if cancelled. Wrong PINs and the lockout show on the pad.
Future<bool> askAdminPin(BuildContext context, SettingsService settings) =>
    showPinPad(
      context,
      title: 'Admin PIN',
      onSubmit: (pin) => switch (settings.checkPin(pin)) {
        PinAccepted() => null,
        PinRejected(:final triesLeft) =>
          'Wrong PIN — $triesLeft ${triesLeft == 1 ? 'try' : 'tries'} left',
        PinLocked(:final remaining) =>
          'Too many tries — wait ${remaining.inSeconds.clamp(1, 999)} s',
      },
    );

/// The admin screen (step 26): pick the theme pack, manage its frames, and
/// change the PIN. Reached from the title screen behind [askAdminPin].
///
/// Everything is saved straight away (`photobooth_settings.json`, the pack's
/// `theme.json` and frame JSON files); [onApply] puts a (re)loaded theme into
/// use, so guests get it from the next START.
///
/// It uses the system font whatever the theme's font (a [Theme] above the
/// whole screen, so its dialogs and `Theme.of` lookups get it too).
class AdminScreen extends StatelessWidget {
  const AdminScreen({
    super.key,
    required this.library,
    required this.settings,
    required this.theme,
    required this.onApply,
    required this.onClose,
    this.onOpenFolder,
    this.detect = detectSlots,
    this.imageFor = _fileImage,
  });

  final ThemeLibrary library;
  final SettingsService settings;

  /// The theme in use when the screen opened.
  final LoadedTheme theme;

  /// Makes [theme] the app's look: colours, art, frames and sounds.
  final Future<void> Function(LoadedTheme theme) onApply;
  final VoidCallback onClose;

  /// Opens a folder in Finder / Explorer. Null hides "Open folder" (iPad:
  /// use the Files app).
  final Future<void> Function(Directory folder)? onOpenFolder;

  /// Finds a frame's photo windows (seam for tests).
  final Future<DetectedSlots?> Function(Uint8List bytes) detect;

  /// Image for a file on disk (seam for tests: `FileImage` never loads on
  /// the widget-test clock).
  final ImageProvider Function(String path) imageFor;

  static ImageProvider _fileImage(String path) => FileImage(File(path));

  @override
  Widget build(BuildContext context) => Theme(
    data: AppPalette.of(context).systemFontTheme,
    child: _AdminBody(screen: this),
  );
}

class _AdminBody extends StatefulWidget {
  const _AdminBody({required this.screen});

  final AdminScreen screen;

  @override
  State<_AdminBody> createState() => _AdminScreenState();
}

/// Empties Flutter's image cache. A file image is cached by its path, so a
/// pack image replaced under the same name (e.g. a new `background.png`)
/// would keep showing the old picture until the app restarts.
void forgetCachedImages() {
  PaintingBinding.instance.imageCache
    ..clear()
    ..clearLiveImages();
}

class _AdminScreenState extends State<_AdminBody> {
  late LoadedTheme _theme = widget.screen.theme;
  List<ThemePackInfo>? _packs;
  List<PackFrame>? _frames;
  String? _busy;
  String? _error;

  @override
  void initState() {
    super.initState();
    forgetCachedImages(); // fresh thumbnails if files changed meanwhile
    _refresh();
  }

  Future<void> _refresh() async {
    try {
      final packs = await widget.screen.library.list();
      final id = _theme.id;
      final frames = id == null ? null : await widget.screen.library.frames(id);
      if (!mounted) return;
      setState(() {
        _packs = packs;
        _frames = frames;
      });
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not read the themes: $e');
    }
  }

  /// Runs [action] with a busy banner; errors show in red.
  Future<void> _run(String what, Future<void> Function() action) async {
    setState(() {
      _busy = what;
      _error = null;
    });
    try {
      await action();
    } catch (e) {
      if (mounted) setState(() => _error = e is StateError ? e.message : '$e');
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  /// Loads theme [id] (null = built-in), saves it as the choice and puts it
  /// into use.
  Future<void> _use(String? id) => _run('Loading theme…', () async {
    forgetCachedImages();
    final theme = await widget.screen.library.load(id);
    await widget.screen.settings.setActiveTheme(theme.id);
    await widget.screen.onApply(theme);
    if (!mounted) return;
    setState(() => _theme = theme);
    await _refresh();
  });

  Future<void> _reload() => _use(_theme.id);

  Future<void> _newTheme() async {
    final name = await _askName();
    if (name == null) return;
    await _run('Copying the built-in look…', () async {
      final pack = await widget.screen.library.createFromBuiltIn(name);
      await _refresh();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Created "${pack.id}". Change its files, then use it.',
            ),
          ),
        );
      }
    });
  }

  Future<void> _changePin() async {
    String? first;
    final typed = await showPinPad(
      context,
      title: 'New PIN',
      onSubmit: (pin) {
        first = pin;
        return null;
      },
    );
    if (!typed || !mounted) return;
    final confirmed = await showPinPad(
      context,
      title: 'Type the new PIN again',
      onSubmit: (pin) =>
          pin == first ? null : "That doesn't match — type the new PIN again",
    );
    if (!confirmed || !mounted) return;
    await _run('Saving PIN…', () async {
      await widget.screen.settings.changePin(first!);
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('PIN changed.')));
      }
    });
  }

  Future<void> _setFrame(
    PackFrame frame, {
    bool? on,
    bool? isDefault,
    int? bleed,
  }) => _run('Saving…', () async {
    final id = _theme.id!;
    final options = await widget.screen.library.frameOptions(id);
    await widget.screen.library.saveFrameOptions(
      id,
      options.withFrame(frame.name, on: on, isDefault: isDefault, bleed: bleed),
    );
    final theme = await widget.screen.library.load(id);
    await widget.screen.onApply(theme);
    if (!mounted) return;
    setState(() => _theme = theme);
    await _refresh();
  });

  /// Shows [frame]'s slots (detected if it has no JSON, or when [findAgain])
  /// and saves them if the admin confirms.
  Future<void> _slots(PackFrame frame, {bool findAgain = false}) async {
    final template = frame.template;
    final detect = findAgain || template == null;
    DetectedSlots? result;
    if (detect) {
      await _run('Finding the photo windows…', () async {
        result = await widget.screen.detect(
          await File(frame.path).readAsBytes(),
        );
      });
      if (!mounted) return;
      final found = result;
      if (found == null) {
        setState(
          () => _error ??=
              'No photo windows found in ${p.basename(frame.path)}. Windows '
              'must be plain white; or add its .json by hand.',
        );
        return;
      }
      final size = Size(found.width.toDouble(), found.height.toDouble());
      if (!FrameLayout.sheetSizes.contains(size)) {
        setState(
          () => _error =
              '${p.basename(frame.path)} is ${found.width}×${found.height}; '
              'frames must be 1200×1800 or 1800×1200.',
        );
        return;
      }
    }
    final found = result;
    final choice = await showDialog<_SlotChoice>(
      context: context,
      builder: (context) => _SlotDialog(
        name: p.basename(frame.path),
        image: widget.screen.imageFor(frame.path),
        size: found != null
            ? Size(found.width.toDouble(), found.height.toDouble())
            : template!.layout.size,
        slots: found != null
            ? [for (final s in found.slots) PhotoSlot(s[0], s[1], s[2], s[3])]
            : template!.layout.withBleed(frame.bleed).slots,
        photos: found?.photos ?? template!.layout.photosToSelect,
        detected: found != null,
      ),
    );
    if (!mounted || choice == null) return;
    if (choice.findAgain) return _slots(frame, findAgain: true);
    if (found == null) return;
    await _run('Saving slots…', () async {
      await widget.screen.library.saveSlots(
        frame.path,
        choice.photos,
        found.slots,
      );
      final theme = await widget.screen.library.load(_theme.id);
      await widget.screen.onApply(theme);
      if (!mounted) return;
      setState(() => _theme = theme);
      await _refresh();
    });
  }

  Future<String?> _askName() => showDialog<String>(
    context: context,
    builder: (context) => const _NameDialog(),
  );

  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Scaffold(
      backgroundColor: palette.background,
      appBar: AppBar(
        title: const Text('Admin'),
        backgroundColor: palette.red,
        foregroundColor: Colors.white,
        automaticallyImplyLeading: false,
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: FilledButton.tonal(
              onPressed: widget.screen.onClose,
              child: const Text('Close'),
            ),
          ),
        ],
        bottom: _busy == null
            ? null
            : const PreferredSize(
                preferredSize: Size.fromHeight(4),
                child: LinearProgressIndicator(),
              ),
      ),
      body: AbsorbPointer(
        absorbing: _busy != null,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1100),
            child: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                if (_busy != null) _banner(_busy!, Colors.black54),
                if (_error != null)
                  _banner(_error!, palette.red, key: const Key('admin-error')),
                _themeSection(palette),
                if (_theme.id != null) _framesSection(palette),
                _pinSection(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _banner(String text, Color colour, {Key? key}) => Padding(
    key: key,
    padding: const EdgeInsets.only(bottom: 16),
    child: Text(text, style: TextStyle(color: colour, fontSize: 18)),
  );

  Widget _section(String title, List<Widget> children) => Card(
    margin: const EdgeInsets.only(bottom: 24),
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    ),
  );

  Widget _themeSection(AppPalette palette) {
    final packs = _packs;
    return _section('Theme', [
      Text('In use: ${_theme.name}', key: const Key('admin-current')),
      for (final w in _theme.warnings)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.warning_amber, color: Colors.orange),
              const SizedBox(width: 8),
              Expanded(child: Text(w)),
            ],
          ),
        ),
      const SizedBox(height: 12),
      if (packs == null)
        const LinearProgressIndicator()
      else ...[
        _themeTile(
          null,
          LoadedTheme.builtInName,
          ResizeImage(
            ThemeArt.builtIn.titleBackground.variants.first.image,
            width: 240,
          ),
        ),
        for (final pack in packs)
          _themeTile(pack.id, pack.name, _backgroundOf(pack.directory)),
      ],
      const SizedBox(height: 12),
      Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          OutlinedButton.icon(
            onPressed: _reload,
            icon: const Icon(Icons.refresh),
            label: const Text('Reload'),
          ),
          OutlinedButton.icon(
            onPressed: _newTheme,
            icon: const Icon(Icons.add),
            label: const Text('New theme from built-in'),
          ),
          if (widget.screen.onOpenFolder != null)
            OutlinedButton.icon(
              onPressed: () =>
                  widget.screen.onOpenFolder!(widget.screen.library.root),
              icon: const Icon(Icons.folder_open),
              label: const Text('Open themes folder'),
            ),
        ],
      ),
      const SizedBox(height: 8),
      SelectableText(
        'Themes folder: ${widget.screen.library.root.path}',
        style: const TextStyle(color: Colors.black54),
      ),
    ]);
  }

  ImageProvider? _backgroundOf(Directory dir) {
    for (final ext in const ['.png', '.jpg', '.jpeg']) {
      final path = p.join(dir.path, 'background$ext');
      if (File(path).existsSync()) {
        return ResizeImage(widget.screen.imageFor(path), width: 240);
      }
    }
    return null;
  }

  Widget _themeTile(String? id, String name, ImageProvider? thumbnail) {
    final inUse = id == _theme.id;
    return ListTile(
      key: Key('theme-${id ?? 'built-in'}'),
      contentPadding: EdgeInsets.zero,
      leading: SizedBox(
        width: 96,
        height: 54,
        child: thumbnail == null
            ? const ColoredBox(color: Colors.black12)
            : Image(
                image: thumbnail,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) =>
                    const ColoredBox(color: Colors.black12),
              ),
      ),
      title: Text(name),
      subtitle: id == null ? null : Text('Folder: $id'),
      trailing: inUse
          ? const Chip(label: Text('In use'))
          : FilledButton(onPressed: () => _use(id), child: const Text('Use')),
    );
  }

  Widget _framesSection(AppPalette palette) {
    final frames = _frames;
    return _section('Frames', [
      const Text(
        'Put frame images in the theme\'s frames/ folder, then press Reload. '
        'A frame without its .json needs its photo windows found and saved '
        'before guests see it.',
      ),
      const SizedBox(height: 12),
      if (frames == null)
        const LinearProgressIndicator()
      else if (frames.isEmpty)
        const Text('No frames in this theme: guests get the built-in frames.')
      else
        for (final f in frames) _frameRow(f, palette),
    ]);
  }

  Widget _frameRow(PackFrame f, AppPalette palette) {
    final usable = f.template != null;
    final status = !usable
        ? (f.hasJson ? f.problem ?? 'Not usable' : 'Photo windows not set yet')
        : f.on
        ? (f.isDefault ? 'Offered · first choice' : 'Offered')
        : 'Switched off';
    return Padding(
      key: Key('frame-${f.name}'),
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          SizedBox(
            width: 60,
            height: 90,
            child: Image(
              image: ResizeImage(widget.screen.imageFor(f.path), width: 120),
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) =>
                  const ColoredBox(color: Colors.black12),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(p.basename(f.path)),
                Text(
                  status,
                  style: TextStyle(
                    color: usable ? Colors.black54 : palette.red,
                  ),
                ),
              ],
            ),
          ),
          if (usable) ...[
            Tooltip(
              message: 'Edge bleed: grow every photo by this many pixels',
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Less bleed',
                    onPressed: f.bleed > 0
                        ? () => _setFrame(f, bleed: f.bleed - 1)
                        : null,
                    icon: const Icon(Icons.remove),
                  ),
                  Text('${f.bleed} px', key: Key('bleed-${f.name}')),
                  IconButton(
                    tooltip: 'More bleed',
                    onPressed: f.bleed < 20
                        ? () => _setFrame(f, bleed: f.bleed + 1)
                        : null,
                    icon: const Icon(Icons.add),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: f.isDefault ? 'First choice' : 'Make first choice',
              onPressed: () => _setFrame(f, isDefault: !f.isDefault),
              icon: Icon(
                f.isDefault ? Icons.star : Icons.star_border,
                color: f.isDefault ? palette.gold : null,
              ),
            ),
            Switch(
              key: Key('frame-on-${f.name}'),
              value: f.on,
              onChanged: (on) => _setFrame(f, on: on),
            ),
            TextButton(onPressed: () => _slots(f), child: const Text('Slots')),
          ] else
            FilledButton(
              key: Key('find-slots-${f.name}'),
              onPressed: () => _slots(f),
              child: const Text('Find photo windows'),
            ),
        ],
      ),
    );
  }

  Widget _pinSection() => _section('Admin PIN', [
    if (widget.screen.settings.usingDefaultPin)
      Text(
        'Still the built-in PIN. Change it before the event.',
        style: TextStyle(color: AppPalette.of(context).red),
      ),
    const SizedBox(height: 8),
    OutlinedButton.icon(
      onPressed: _changePin,
      icon: const Icon(Icons.pin),
      label: const Text('Change PIN'),
    ),
  ]);
}

/// Asks for a new theme's name. Owns its text controller, so the field
/// outlives the dialog's closing animation (disposing the controller as soon
/// as the dialog returned crashed the screen).
class _NameDialog extends StatefulWidget {
  const _NameDialog();

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('New theme'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Makes a new theme folder with a copy of the built-in look '
          '(frames, background, buttons, sounds, colours) to change.',
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _name,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Name',
            hintText: 'e.g. Easter 2027',
          ),
          onSubmitted: (v) => Navigator.of(context).pop(v),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () => Navigator.of(context).pop(_name.text),
        child: const Text('Create'),
      ),
    ],
  );
}

class _SlotChoice {
  const _SlotChoice({required this.photos, this.findAgain = false});

  final int photos;
  final bool findAgain;
}

/// A frame with its photo windows outlined and numbered in print order.
/// [detected]: the slots were just found; Save writes them with the chosen
/// photo count. Otherwise the frame's current slots are shown (bleed
/// included) with "Find again".
class _SlotDialog extends StatefulWidget {
  const _SlotDialog({
    required this.name,
    required this.image,
    required this.size,
    required this.slots,
    required this.photos,
    required this.detected,
  });

  final String name;
  final ImageProvider image;
  final Size size;
  final List<PhotoSlot> slots;
  final int photos;
  final bool detected;

  @override
  State<_SlotDialog> createState() => _SlotDialogState();
}

class _SlotDialogState extends State<_SlotDialog> {
  late int _photos = widget.photos.clamp(1, widget.slots.length);

  @override
  Widget build(BuildContext context) {
    final n = widget.slots.length;
    return AlertDialog(
      title: Text(widget.name),
      content: SizedBox(
        width: 640,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 520),
              child: AspectRatio(
                aspectRatio: widget.size.aspectRatio,
                child: CustomPaint(
                  foregroundPainter: SlotPainter(widget.slots, widget.size),
                  child: Image(
                    image: widget.image,
                    fit: BoxFit.fill,
                    errorBuilder: (_, _, _) =>
                        const ColoredBox(color: Colors.black12),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              '$n photo windows, filled in the numbered order. Check that '
              'each outline covers its window.',
            ),
            const SizedBox(height: 8),
            if (widget.detected)
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Text('Guest picks'),
                  IconButton(
                    tooltip: 'Fewer photos',
                    onPressed: _photos > 1
                        ? () => setState(() => _photos--)
                        : null,
                    icon: const Icon(Icons.remove),
                  ),
                  Text('$_photos', key: const Key('slot-photos')),
                  IconButton(
                    tooltip: 'More photos',
                    onPressed: _photos < n
                        ? () => setState(() => _photos++)
                        : null,
                    icon: const Icon(Icons.add),
                  ),
                  Text(_photos == 1 ? 'photo' : 'photos'),
                ],
              )
            else
              Text('Guest picks $_photos photos.'),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        if (widget.detected)
          FilledButton(
            onPressed: () =>
                Navigator.of(context).pop(_SlotChoice(photos: _photos)),
            child: const Text('Save slots'),
          )
        else
          OutlinedButton(
            onPressed: () =>
                Navigator.of(context)
                    .pop(_SlotChoice(photos: _photos, findAgain: true)),
            child: const Text('Find again'),
          ),
      ],
    );
  }
}

/// Outlines [slots] (in [frameSize] pixels) scaled to the canvas, numbered
/// 1, 2, … in print order.
@visibleForTesting
class SlotPainter extends CustomPainter {
  SlotPainter(this.slots, this.frameSize);

  final List<PhotoSlot> slots;
  final Size frameSize;

  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / frameSize.width;
    final sy = size.height / frameSize.height;
    final fill = Paint()..color = const Color(0x5532A0FF);
    final edge = Paint()
      ..color = const Color(0xFF1565C0)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    for (final (i, s) in slots.indexed) {
      final rect = Rect.fromLTWH(
        s.x * sx,
        s.y * sy,
        s.width * sx,
        s.height * sy,
      );
      canvas
        ..drawRect(rect, fill)
        ..drawRect(rect, edge);
      final label = TextPainter(
        text: TextSpan(
          text: '${i + 1}',
          style: const TextStyle(
            color: Color(0xFF0D47A1),
            fontSize: 22,
            fontWeight: FontWeight.bold,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      label.paint(canvas, rect.center - Offset(label.width, label.height) / 2);
      label.dispose();
    }
  }

  @override
  bool shouldRepaint(SlotPainter old) =>
      !listEquals(old.slots, slots) || old.frameSize != frameSize;
}
