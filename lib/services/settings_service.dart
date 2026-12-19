import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Settings the admin changes on the device (step 26), saved in
/// `<app documents>/photobooth_settings.json` so they survive restarts and
/// app updates:
///
/// - [activeTheme]: the theme pack folder name, or null for the built-in look;
/// - [filtersEnabled]: the "Pick your look" screen (step 27);
/// - [gesturesEnabled] and [autoCountdown]: hand gestures and the automatic
///   countdown on the camera screen;
/// - the admin PIN (6 digits), stored as a salted SHA-256 hash.
///
/// A missing or broken file gives the defaults (built-in theme, the
/// build-time PIN), so a bad file never stops the app. Keys this version
/// doesn't know are kept when saving.
class SettingsService {
  SettingsService(
    this.file, {
    required String defaultPin,
    this.defaultFilters = true,
    this.defaultGestures = true,
    this.defaultAutoCountdown = true,
    DateTime Function()? clock,
    Random? random,
  }) : _defaultPin = isValidPin(defaultPin) ? defaultPin : fallbackPin,
       _clock = clock ?? DateTime.now,
       _random = random ?? Random.secure() {
    if (!isValidPin(defaultPin)) {
      debugPrint(
        'SettingsService: ADMIN_PIN must be $pinLength digits; '
        'using $fallbackPin.',
      );
    }
  }

  /// `<app documents>/photobooth_settings.json`, loaded.
  static Future<SettingsService> inDocuments({
    required String defaultPin,
    bool defaultFilters = true,
    bool defaultGestures = true,
    bool defaultAutoCountdown = true,
  }) async {
    final docs = await getApplicationDocumentsDirectory();
    final service = SettingsService(
      File(p.join(docs.path, fileName)),
      defaultPin: defaultPin,
      defaultFilters: defaultFilters,
      defaultGestures: defaultGestures,
      defaultAutoCountdown: defaultAutoCountdown,
    );
    await service.load();
    return service;
  }

  static const fileName = 'photobooth_settings.json';
  static const pinLength = 6;

  /// The PIN when no valid `ADMIN_PIN` was built in and none was saved.
  static const fallbackPin = '000000';

  /// Wrong PINs in a row before [lockout].
  static const maxTries = 5;
  static const lockout = Duration(seconds: 60);

  final File file;

  /// [filtersEnabled] until the admin sets it (`--dart-define=FILTERS`).
  final bool defaultFilters;

  /// [gesturesEnabled] until the admin sets it (`--dart-define=GESTURE`).
  final bool defaultGestures;

  /// [autoCountdown] until the admin sets it (`--dart-define=AUTO_COUNTDOWN`).
  final bool defaultAutoCountdown;
  final String _defaultPin;
  final DateTime Function() _clock;
  final Random _random;

  Map<String, Object?> _data = {};
  int _wrongTries = 0;
  DateTime? _lockedUntil;

  static bool isValidPin(String pin) => RegExp(r'^\d{6}$').hasMatch(pin);

  /// Reads [file]. Missing or broken → defaults (logged).
  Future<void> load() async {
    _data = {};
    if (!await file.exists()) return;
    try {
      final data = jsonDecode(await file.readAsString());
      if (data is Map<String, Object?>) {
        _data = data;
      } else {
        debugPrint('SettingsService: ${file.path} is not an object; ignored.');
      }
    } catch (error) {
      debugPrint('SettingsService: could not read ${file.path}: $error');
    }
  }

  // ---------------------------------------------------------------------------
  // Theme

  /// The chosen theme pack folder, or null for the built-in look.
  String? get activeTheme {
    final value = _data['theme'];
    return value is String && value.isNotEmpty ? value : null;
  }

  Future<void> setActiveTheme(String? id) async {
    if (id == null || id.isEmpty) {
      _data.remove('theme');
    } else {
      _data['theme'] = id;
    }
    await _save();
  }

  // ---------------------------------------------------------------------------
  // Guest options

  /// Whether guests get the "Pick your look" screen (step 27). Saved as
  /// `"filters": true|false`; [defaultFilters] until the admin sets it.
  bool get filtersEnabled {
    final value = _data['filters'];
    return value is bool ? value : defaultFilters;
  }

  Future<void> setFiltersEnabled(bool on) async {
    _data['filters'] = on;
    await _save();
  }

  /// Whether an open palm can start or shorten the countdown. Saved as
  /// `"gestures": true|false`; [defaultGestures] until the admin sets it.
  bool get gesturesEnabled {
    final value = _data['gestures'];
    return value is bool ? value : defaultGestures;
  }

  Future<void> setGesturesEnabled(bool on) async {
    _data['gestures'] = on;
    await _save();
  }

  /// Whether the camera screen counts down by itself; when off, each photo
  /// starts with a palm or the Capture button. Saved as
  /// `"autoCountdown": true|false`; [defaultAutoCountdown] until set.
  bool get autoCountdown {
    final value = _data['autoCountdown'];
    return value is bool ? value : defaultAutoCountdown;
  }

  Future<void> setAutoCountdown(bool on) async {
    _data['autoCountdown'] = on;
    await _save();
  }

  // ---------------------------------------------------------------------------
  // PIN

  /// Whether the PIN is still the built-in one (never changed here).
  bool get usingDefaultPin => _savedPin == null;

  /// Checks [pin]. Wrong [maxTries] times in a row locks checking for
  /// [lockout] (in memory: a restart clears it). A right PIN resets the
  /// count.
  PinCheck checkPin(String pin) {
    final locked = lockedFor;
    if (locked != null) return PinLocked(locked);

    if (_matches(pin)) {
      _wrongTries = 0;
      return const PinAccepted();
    }
    _wrongTries++;
    if (_wrongTries >= maxTries) {
      _wrongTries = 0;
      _lockedUntil = _clock().add(lockout);
      return const PinLocked(lockout);
    }
    return PinRejected(maxTries - _wrongTries);
  }

  /// Time left before PINs are checked again, or null if not locked.
  Duration? get lockedFor {
    final until = _lockedUntil;
    if (until == null) return null;
    final left = until.difference(_clock());
    if (left <= Duration.zero) {
      _lockedUntil = null;
      return null;
    }
    return left;
  }

  /// Saves [pin] (must be 6 digits) as the new admin PIN.
  Future<void> changePin(String pin) async {
    if (!isValidPin(pin)) {
      throw ArgumentError.value(pin, 'pin', 'must be $pinLength digits');
    }
    final salt = base64Encode(
      List<int>.generate(16, (_) => _random.nextInt(256)),
    );
    _data['pin'] = {'salt': salt, 'sha256': _hash(salt, pin)};
    await _save();
  }

  ({String salt, String sha256})? get _savedPin {
    final value = _data['pin'];
    if (value is Map<String, Object?> &&
        value['salt'] is String &&
        value['sha256'] is String) {
      return (
        salt: value['salt']! as String,
        sha256: value['sha256']! as String,
      );
    }
    return null;
  }

  bool _matches(String pin) {
    if (!isValidPin(pin)) return false;
    final saved = _savedPin;
    if (saved == null) return pin == _defaultPin;
    return _hash(saved.salt, pin) == saved.sha256;
  }

  static String _hash(String salt, String pin) =>
      sha256.convert(utf8.encode('$salt:$pin')).toString();

  /// Writes to a temporary file, then renames it over [file], so a crash
  /// mid-write never leaves a half-written settings file.
  Future<void> _save() async {
    await file.parent.create(recursive: true);
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(
      const JsonEncoder.withIndent('  ').convert(_data),
      flush: true,
    );
    await temp.rename(file.path);
  }
}

/// Result of [SettingsService.checkPin].
sealed class PinCheck {
  const PinCheck();
}

class PinAccepted extends PinCheck {
  const PinAccepted();
}

class PinRejected extends PinCheck {
  const PinRejected(this.triesLeft);

  /// Wrong tries left before the lockout.
  final int triesLeft;
}

class PinLocked extends PinCheck {
  const PinLocked(this.remaining);

  final Duration remaining;
}
