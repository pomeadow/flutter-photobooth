import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';

/// One preloaded sound. Abstracted so tests (and machines without audio)
/// don't need a real audio device.
abstract class SoundEffect {
  Future<void> load(String asset);

  /// Plays from the start (restarting if already playing).
  Future<void> play();
  Future<void> stop();
  Future<void> setVolume(double volume);
  Future<void> dispose();
}

/// The raw player under a [PreparedSoundEffect] (tests fake it).
abstract class SoundPlayer {
  /// Loads [asset] (`assets/…` or a file path), ready at the start.
  Future<void> prepare(String asset);

  /// Drops the loaded sound, so the next [prepare] loads it afresh.
  Future<void> unload();
  Future<void> resume();
  Future<void> stop();
  Future<void> setVolume(double volume);

  /// Fires when the sound plays to its end.
  Stream<void> get completed;
  Future<void> dispose();
}

/// [SoundPlayer] backed by the `audioplayers` package.
class AudioplayersSoundPlayer implements SoundPlayer {
  final AudioPlayer _player = AudioPlayer();

  @override
  Future<void> prepare(String asset) async {
    await _player.setReleaseMode(ReleaseMode.stop);
    await _player.setSource(
      asset.startsWith('assets/')
          // AssetSource paths are relative to `assets/`.
          ? AssetSource(asset.replaceFirst(RegExp('^assets/'), ''))
          // A theme pack's sound file (step 26).
          : DeviceFileSource(asset),
    );
  }

  // macOS: release clears the player's item and URL; without it, setting
  // the same source again is a no-op and the old (rewound) item stays.
  @override
  Future<void> unload() => _player.release();

  @override
  Future<void> resume() => _player.resume();

  @override
  Future<void> stop() => _player.stop();

  @override
  Future<void> setVolume(double volume) => _player.setVolume(volume);

  @override
  Stream<void> get completed => _player.onPlayerComplete;

  @override
  Future<void> dispose() => _player.dispose();
}

/// A [SoundEffect] that is always freshly loaded when it plays,
/// to ensure no delays in sounds.
class PreparedSoundEffect implements SoundEffect {
  PreparedSoundEffect([SoundPlayer? player])
    : _player = player ?? AudioplayersSoundPlayer();

  final SoundPlayer _player;
  String? _asset;

  /// Loaded and at the start, not played since.
  bool _fresh = false;

  /// The reload in progress (or done).
  Future<void> _ready = Future.value();
  StreamSubscription<void>? _completed;

  @override
  Future<void> load(String asset) async {
    _asset = asset;
    await _player.prepare(asset);
    _fresh = true;
    _completed ??= _player.completed.listen((_) => _reload());
  }

  @override
  Future<void> play() async {
    await _ready;
    if (!_fresh) {
      // Still playing (or a reload failed): restart from a fresh load.
      await _player.stop();
      _reload();
      await _ready;
    }
    _fresh = false;
    await _player.resume();
  }

  @override
  Future<void> stop() async {
    await _ready;
    if (_fresh) return; // not played since loading: nothing to stop
    await _player.stop();
    _reload();
  }

  void _reload() {
    final asset = _asset;
    if (asset == null) return;
    _fresh = false;
    _ready = _ready.then((_) async {
      try {
        await _player.unload();
        await _player.prepare(asset);
        _fresh = true;
      } catch (error) {
        debugPrint('SoundService: reloading $asset failed: $error');
      }
    });
  }

  @override
  Future<void> setVolume(double volume) => _player.setVolume(volume);

  @override
  Future<void> dispose() async {
    _asset = null;
    await _completed?.cancel();
    await _player.dispose();
  }
}

/// A theme's button sound (`sounds/<name>.*`), one per button kind that
/// `theme.json` styles: forward (START, Next, Print), back (Back, Start Over)
/// and the stepper's − / +.
enum ButtonSound {
  /// The title screen's START (its own, so it can be festive).
  start,
  forward,
  back,
  stepper,

  /// Picking or unpicking a photo, template or look (and Select all).
  select,
}

/// The photobooth's sound effects.
///
/// Port of py-photobooth `ui/camera_screen.py` sound handling:
/// - [playTimer] at countdown tick 4 (`timer.m4a`; Python:
///   `multi-sleigh-bells.wav`)
/// - on capture: [stopTimer], then [playShutter] (`shutter.m4a`; Python:
///   `camera-flash_join.wav`)
///
/// Every call swallows and logs errors: a sound problem must never stop a
/// guest's photos being taken.
class SoundService {
  SoundService({SoundEffect Function()? createEffect})
    : _create = createEffect ?? PreparedSoundEffect.new;

  static const timerAsset = 'assets/sounds/timer.m4a';
  static const shutterAsset = 'assets/sounds/shutter.m4a';

  /// Default timer-sound fade-out when stopped at capture. Python stopped
  /// instantly; pass `fade: Duration.zero` for that.
  static const defaultTimerFade = Duration(milliseconds: 250);

  final SoundEffect Function() _create;
  SoundEffect? _timerSound;
  SoundEffect? _shutter;
  final Map<ButtonSound, SoundEffect> _buttons = {};
  int _fadeGeneration = 0;

  /// Preloads both sounds. Call at startup, and again to switch theme.
  ///
  /// [timer] / [shutter] are asset paths (`assets/…`) or files (a theme
  /// pack's `sounds/`). A file that fails to load falls back to the built-in
  /// sound. [buttons] are a theme's button sounds: there are no built-in
  /// ones, so a missing or broken one is silent. Any sounds loaded before
  /// are disposed.
  Future<void> load({
    String timer = timerAsset,
    String shutter = shutterAsset,
    Map<ButtonSound, String> buttons = const {},
  }) async {
    await dispose();
    _timerSound = await _loaded(timer) ?? await _fallback(timer, timerAsset);
    _shutter = await _loaded(shutter) ?? await _fallback(shutter, shutterAsset);
    for (final MapEntry(:key, :value) in buttons.entries) {
      if (await _loaded(value) case final effect?) _buttons[key] = effect;
    }
  }

  Future<SoundEffect?> _fallback(String tried, String builtIn) =>
      tried == builtIn ? Future.value() : _loaded(builtIn);

  Future<void> playTimer() async {
    final sound = _timerSound;
    if (sound == null) return;
    _fadeGeneration++; // cancel any fade in progress
    await _guard('play timer sound', () async {
      await sound.setVolume(1);
      await sound.play();
    });
  }

  /// Stops the timer sound, fading out over [fade] (in ~10 steps).
  Future<void> stopTimer({Duration fade = defaultTimerFade}) async {
    final sound = _timerSound;
    if (sound == null) return;
    final generation = ++_fadeGeneration;
    await _guard('stop timer sound', () async {
      const steps = 10;
      if (fade > Duration.zero) {
        for (var i = steps - 1; i >= 0; i--) {
          await Future<void>.delayed(fade ~/ steps);
          if (generation != _fadeGeneration) return; // restarted
          await sound.setVolume(i / steps);
        }
      }
      await sound.stop();
      await sound.setVolume(1);
    });
  }

  Future<void> playShutter() async {
    final shutter = _shutter;
    if (shutter == null) return;
    await _guard('play shutter', shutter.play);
  }

  /// A button's sound, if the theme has one for [kind].
  Future<void> playButton(ButtonSound kind) async {
    final sound = _buttons[kind];
    if (sound == null) return;
    await _guard('play ${kind.name} sound', sound.play);
  }

  Future<void> dispose() async {
    _fadeGeneration++;
    for (final effect in [_timerSound, _shutter, ..._buttons.values]) {
      if (effect != null) await _guard('dispose', effect.dispose);
    }
    _timerSound = _shutter = null;
    _buttons.clear();
  }

  Future<SoundEffect?> _loaded(String asset) async {
    final effect = _create();
    try {
      await effect.load(asset);
      return effect;
    } catch (error) {
      debugPrint('SoundService: could not load $asset: $error');
      await _guard('dispose', effect.dispose);
      return null;
    }
  }

  static Future<void> _guard(
    String what,
    Future<void> Function() action,
  ) async {
    try {
      await action();
    } catch (error) {
      debugPrint('SoundService: $what failed: $error');
    }
  }
}
