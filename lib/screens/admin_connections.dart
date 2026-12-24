import 'package:material_ui/material_ui.dart';

import '../services/camera/capture_server.dart';
import '../services/drive_upload_service.dart';
import '../services/printer_service.dart';
import '../services/settings_service.dart';

/// The admin screen's "Connections" card: the camera server (photos from the
/// tethered camera), the printer (mock or the print server) and the Drive
/// uploader (+ its API key), each with its address and a Test button. Saved in [settings]; applies from the next
/// guest.
class ConnectionSettings extends StatefulWidget {
  const ConnectionSettings({
    super.key,
    required this.settings,
    required this.run,
    this.testCamera = _testCamera,
    this.testPrinter = _testPrinter,
    this.testDrive = _testDrive,
  });

  final SettingsService settings;

  /// The admin screen's busy/error wrapper: errors thrown by the action
  /// show in red at the top.
  final Future<void> Function(String what, Future<void> Function() action) run;

  /// Seams for tests.
  final Future<CaptureServerHealth> Function(String server) testCamera;
  final Future<String?> Function(String server) testPrinter;

  /// Null = the server and key are fine, else what went wrong.
  final Future<String?> Function(String server, String apiKey) testDrive;

  static Future<CaptureServerHealth> _testCamera(String server) =>
      CaptureServer(server: Uri.parse(server)).health();

  static Future<String?> _testPrinter(String server) =>
      NetworkPrinterService.checkReachable(Uri.parse(server));

  static Future<String?> _testDrive(String server, String apiKey) =>
      NetworkDriveUploadService(
        server: Uri.parse(server),
        apiKey: apiKey.isEmpty ? null : apiKey,
        timeout: const Duration(seconds: 15),
      ).check();

  static const addressHint =
      'Use an address like http://photobooth-mac.local:8767';

  @override
  State<ConnectionSettings> createState() => _ConnectionSettingsState();
}

class _ConnectionSettingsState extends State<ConnectionSettings> {
  SettingsService get _settings => widget.settings;

  late final _captureAddress = TextEditingController(
    text: _settings.captureServer,
  );
  late final _printAddress = TextEditingController(text: _settings.printServer);
  late final _driveAddress = TextEditingController(text: _settings.driveServer);
  late final _driveKey = TextEditingController(text: _settings.driveApiKey);
  bool _showKey = false;

  /// The last Test result per server: (ok, message).
  ({bool ok, String text})? _captureTest;
  ({bool ok, String text})? _printTest;
  ({bool ok, String text})? _driveTest;

  @override
  void dispose() {
    _captureAddress.dispose();
    _printAddress.dispose();
    _driveAddress.dispose();
    _driveKey.dispose();
    super.dispose();
  }

  String _checked(TextEditingController field) {
    final address = field.text.trim();
    if (!SettingsService.isValidAddress(address)) {
      throw StateError(ConnectionSettings.addressHint);
    }
    return address;
  }

  Future<void> _save(Future<void> Function() action) =>
      widget.run('Saving…', () async {
        await action();
        if (mounted) setState(() {});
      });

  Future<void> _saveCapture({bool? on}) => _save(
    () => _settings.setCapture(
      on: on ?? _settings.captureOn,
      server: _checked(_captureAddress),
    ),
  );

  Future<void> _savePrinter({PrinterMode? mode}) => _save(
    () => _settings.setPrinter(
      mode: mode ?? _settings.printerMode,
      server: _checked(_printAddress),
    ),
  );

  Future<void> _saveDrive({bool? on}) {
    final turnOn = on ?? _settings.driveOn;
    return _save(
      () => _settings.setDrive(
        on: turnOn,
        // Off may keep an empty address; on needs a valid one.
        server: turnOn || _driveAddress.text.trim().isNotEmpty
            ? _checked(_driveAddress)
            : '',
        apiKey: _driveKey.text,
      ),
    );
  }

  Future<void> _testDriveServer() => widget.run('Testing…', () async {
    final error = await widget.testDrive(
      _checked(_driveAddress),
      _driveKey.text.trim(),
    );
    if (!mounted) return;
    setState(
      () => _driveTest = error == null
          ? (ok: true, text: 'Drive server reachable; API key accepted')
          : (ok: false, text: error),
    );
  });

  Future<void> _testCapture() => widget.run('Testing…', () async {
    final health = await widget.testCamera(_checked(_captureAddress));
    final text = health.ok
        ? 'Connected: ${health.camera ?? 'camera ready'}'
        : health.reached
        ? 'The camera server answered, but: ${health.error ?? 'no camera'}'
        : health.error ?? 'Not reachable';
    if (mounted) setState(() => _captureTest = (ok: health.ok, text: text));
  });

  Future<void> _testPrint() => widget.run('Testing…', () async {
    final error = await widget.testPrinter(_checked(_printAddress));
    if (!mounted) return;
    setState(
      () => _printTest = error == null
          ? (ok: true, text: 'Print server reachable')
          : (ok: false, text: error),
    );
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Camera server', style: textTheme.titleMedium),
        SwitchListTile(
          key: const Key('capture-switch'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Take photos with the camera server'),
          subtitle: const Text(
            'The camera tethered to a Mac (py-capture-server). If it '
            "doesn't answer, the preview frame is saved instead. Applies "
            'from the next guest.',
          ),
          value: _settings.captureOn,
          onChanged: (on) => _saveCapture(on: on),
        ),
        _addressRow(
          key: 'capture',
          label: 'Camera server address',
          field: _captureAddress,
          onSave: _saveCapture,
          onTest: _testCapture,
        ),
        _result(_captureTest, 'capture-test-result'),
        const SizedBox(height: 24),
        Text('Printer', style: textTheme.titleMedium),
        const SizedBox(height: 8),
        SegmentedButton<PrinterMode>(
          key: const Key('printer-mode'),
          segments: const [
            ButtonSegment(
              value: PrinterMode.mock,
              label: Text('Mock (saves the sheet, prints nothing)'),
            ),
            ButtonSegment(
              value: PrinterMode.network,
              label: Text('Print server'),
            ),
          ],
          selected: {_settings.printerMode},
          onSelectionChanged: (modes) => _savePrinter(mode: modes.first),
        ),
        const SizedBox(height: 12),
        _addressRow(
          key: 'print',
          label: 'Print server address',
          field: _printAddress,
          onSave: _savePrinter,
          onTest: _testPrint,
        ),
        _result(_printTest, 'print-test-result'),
        const SizedBox(height: 24),
        Text('Drive upload', style: textTheme.titleMedium),
        SwitchListTile(
          key: const Key('drive-switch'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Upload to Drive and show the QR code'),
          subtitle: const Text(
            'Each printed sheet and the GIF go to the guest\'s Drive folder '
            '(py-drive-uploader). Applies from the next guest.',
          ),
          value: _settings.driveOn,
          onChanged: (on) => _saveDrive(on: on),
        ),
        _addressRow(
          key: 'drive',
          label: 'Drive server address',
          field: _driveAddress,
          onSave: _saveDrive,
          onTest: _testDriveServer,
        ),
        const SizedBox(height: 12),
        TextField(
          key: const Key('drive-key'),
          controller: _driveKey,
          obscureText: !_showKey,
          autocorrect: false,
          enableSuggestions: false,
          decoration: InputDecoration(
            labelText: 'API key (X-Api-Key; empty = none)',
            border: const OutlineInputBorder(),
            suffixIcon: IconButton(
              tooltip: _showKey ? 'Hide' : 'Show',
              icon: Icon(_showKey ? Icons.visibility_off : Icons.visibility),
              onPressed: () => setState(() => _showKey = !_showKey),
            ),
          ),
          onSubmitted: (_) => _saveDrive(),
        ),
        _result(_driveTest, 'drive-test-result'),
      ],
    );
  }

  Widget _addressRow({
    required String key,
    required String label,
    required TextEditingController field,
    required VoidCallback onSave,
    required VoidCallback onTest,
  }) => Row(
    children: [
      Expanded(
        child: TextField(
          key: Key('$key-address'),
          controller: field,
          keyboardType: TextInputType.url,
          autocorrect: false,
          decoration: InputDecoration(
            labelText: label,
            border: const OutlineInputBorder(),
          ),
          onSubmitted: (_) => onSave(),
        ),
      ),
      const SizedBox(width: 12),
      FilledButton(
        key: Key('$key-save'),
        onPressed: onSave,
        child: const Text('Save'),
      ),
      const SizedBox(width: 8),
      OutlinedButton(
        key: Key('$key-test'),
        onPressed: onTest,
        child: const Text('Test'),
      ),
    ],
  );

  Widget _result(({bool ok, String text})? result, String key) => result == null
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            result.text,
            key: Key(key),
            style: TextStyle(
              color: result.ok ? Colors.green.shade800 : Colors.red.shade800,
            ),
          ),
        );
}
