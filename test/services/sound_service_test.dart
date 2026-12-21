import 'package:flutter_photobooth/services/sound_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// Records calls instead of playing audio.
class FakeEffect implements SoundEffect {
  FakeEffect(this.log, {this.failOn = const {}});

  final List<String> log;
  final Set<String> failOn;
  String asset = '';
  double volume = 1;

  void _record(String call) {
    log.add('${asset.split('/').last}:$call');
    if (failOn.contains(call)) throw Exception('boom: $call');
  }

  @override
  Future<void> load(String a) async {
    asset = a;
    _record('load');
  }

  @override
  Future<void> play() async => _record('play');

  @override
  Future<void> stop() async => _record('stop');

  @override
  Future<void> setVolume(double v) async => volume = v;

  @override
  Future<void> dispose() async => _record('dispose');
}

void main() {
  late List<String> log;
  late List<FakeEffect> effects;
  late SoundService sounds;

  Future<void> setUpSounds({Set<String> failOn = const {}}) async {
    log = [];
    effects = [];
    sounds = SoundService(
      createEffect: () {
        final e = FakeEffect(log, failOn: failOn);
        effects.add(e);
        return e;
      },
    );
    await sounds.load();
  }

  FakeEffect bells() => effects[0];

  test('preloads bells and shutter from the copied assets', () async {
    await setUpSounds();
    expect(effects.map((e) => e.asset), [
      'assets/sounds/timer.m4a',
      'assets/sounds/shutter.m4a',
    ]);
  });

  test('capture sequence: bells, then stop bells, then shutter', () async {
    await setUpSounds();
    log.clear();
    await sounds.playTimer();
    await sounds.stopTimer(fade: Duration.zero);
    await sounds.playShutter();
    expect(log, ['timer.m4a:play', 'timer.m4a:stop', 'shutter.m4a:play']);
  });

  testWidgets('stopTimer fades volume down before stopping', (tester) async {
    await setUpSounds();
    await sounds.playTimer();
    log.clear();

    final stopping = sounds.stopTimer();
    await tester.pump(const Duration(milliseconds: 125));
    expect(bells().volume, inExclusiveRange(0.2, 0.8), reason: 'mid-fade');
    expect(log, isEmpty, reason: 'not stopped yet');

    await tester.pump(const Duration(milliseconds: 200));
    await stopping;
    expect(log, ['timer.m4a:stop']);
    expect(bells().volume, 1, reason: 'reset for next play');
  });

  testWidgets('playing bells again cancels a fade in progress', (tester) async {
    await setUpSounds();
    await sounds.playTimer();
    log.clear();

    final stopping = sounds.stopTimer();
    await tester.pump(const Duration(milliseconds: 100));
    await sounds.playTimer();
    await tester.pump(const Duration(milliseconds: 300));
    await stopping;

    expect(log, ['timer.m4a:play'], reason: 'never stopped');
    expect(bells().volume, 1);
  });

  test('audio failures are swallowed, never thrown', () async {
    await setUpSounds(failOn: {'play', 'stop'});
    await expectLater(sounds.playTimer(), completes);
    await expectLater(sounds.stopTimer(fade: Duration.zero), completes);
    await expectLater(sounds.playShutter(), completes);
  });

  test(
    'a sound that fails to load is skipped; the other still works',
    () async {
      log = [];
      var created = 0;
      sounds = SoundService(
        createEffect: () =>
            FakeEffect(log, failOn: {if (created++ == 0) 'load'}),
      );
      await sounds.load();
      log.clear();

      await sounds.playTimer(); // bells failed to load → no-op
      await sounds.playShutter();
      expect(log, ['shutter.m4a:play']);
    },
  );

  test('dispose releases both sounds', () async {
    await setUpSounds();
    log.clear();
    await sounds.dispose();
    expect(log, ['timer.m4a:dispose', 'shutter.m4a:dispose']);
    await expectLater(sounds.playShutter(), completes);
  });

  test('button sounds: only the ones given; a broken one is silent', () async {
    log = [];
    effects = [];
    sounds = SoundService(
      createEffect: () {
        final e = _FileFails(log);
        effects.add(e);
        return e;
      },
    );
    await sounds.load(
      buttons: {
        ButtonSound.stepper: 'assets/sounds/stepper.m4a',
        ButtonSound.back: '/pack/sounds/back.m4a', // fails to load
      },
    );
    log.clear();
    await sounds.playButton(ButtonSound.stepper);
    await sounds.playButton(ButtonSound.back);
    await sounds.playButton(ButtonSound.forward);
    expect(log, ['stepper.m4a:play'], reason: 'no built-in button sounds');

    log.clear();
    await sounds.dispose();
    expect(log, contains('stepper.m4a:dispose'));
    await sounds.playButton(ButtonSound.stepper);
    expect(log, isNot(contains('stepper.m4a:play')));
  });

  test('theme sound files; a failing one falls back to built-in', () async {
    log = [];
    effects = [];
    sounds = SoundService(
      createEffect: () {
        final e = _FileFails(log);
        effects.add(e);
        return e;
      },
    );
    await sounds.load(timer: '/pack/sounds/timer.wav', shutter: '/pack/s.wav');
    expect(effects.map((e) => e.asset), [
      '/pack/sounds/timer.wav',
      'assets/sounds/timer.m4a',
      '/pack/s.wav',
      'assets/sounds/shutter.m4a',
    ]);
    expect(log, contains('timer.wav:dispose'));

    // Loading again (theme switch) disposes the old sounds first.
    log.clear();
    await sounds.load();
    expect(log.take(2), ['timer.m4a:dispose', 'shutter.m4a:dispose']);
  });
}

/// Fails to load anything that isn't a bundled asset.
class _FileFails extends FakeEffect {
  _FileFails(super.log);

  @override
  Future<void> load(String a) async {
    await super.load(a);
    if (!a.startsWith('assets/')) throw Exception('no such file');
  }
}
