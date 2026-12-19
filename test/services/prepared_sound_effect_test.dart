import 'dart:async';

import 'package:flutter_photobooth/services/sound_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// Records the raw player calls.
class FakePlayer implements SoundPlayer {
  final log = <String>[];
  final _completed = StreamController<void>.broadcast(sync: true);
  bool failPrepare = false;

  void finish() => _completed.add(null);

  @override
  Future<void> prepare(String asset) async {
    log.add('prepare $asset');
    if (failPrepare) throw Exception('gone');
  }

  @override
  Future<void> unload() async => log.add('unload');
  @override
  Future<void> resume() async => log.add('resume');
  @override
  Future<void> stop() async => log.add('stop');
  @override
  Future<void> setVolume(double volume) async => log.add('volume $volume');
  @override
  Stream<void> get completed => _completed.stream;
  @override
  Future<void> dispose() async => log.add('dispose');
}

void main() {
  late FakePlayer player;
  late PreparedSoundEffect effect;

  setUp(() async {
    player = FakePlayer();
    effect = PreparedSoundEffect(player);
    await effect.load('assets/sounds/timer.wav');
    player.log.clear();
  });

  test('the first play just starts the loaded sound', () async {
    await effect.play();
    expect(player.log, ['resume']);
  });

  test('stop reloads, so the next play starts fresh (no rewind)', () async {
    await effect.play();
    await effect.stop();
    await effect.play();
    expect(player.log, [
      'resume',
      'stop',
      'unload',
      'prepare assets/sounds/timer.wav',
      'resume',
    ]);
  });

  test('a sound that played to its end is reloaded too', () async {
    await effect.play();
    player.finish();
    await effect.play();
    expect(player.log, [
      'resume',
      'unload',
      'prepare assets/sounds/timer.wav',
      'resume',
    ]);
  });

  test('stop before any play does nothing', () async {
    await effect.stop();
    expect(player.log, isEmpty);
  });

  test('play while playing restarts from a fresh load', () async {
    await effect.play();
    await effect.play();
    expect(player.log, [
      'resume',
      'stop',
      'unload',
      'prepare assets/sounds/timer.wav',
      'resume',
    ]);
  });

  test('a failed reload is logged; the next play tries again', () async {
    await effect.play();
    player.failPrepare = true;
    await effect.stop();
    await Future<void>.delayed(Duration.zero); // the background reload fails
    player.failPrepare = false;
    await effect.play();
    expect(player.log.last, 'resume');
    expect(
      player.log.where((l) => l.startsWith('prepare')),
      hasLength(2),
      reason: 'failed reload, then a fresh one before playing',
    );
  });

  test('dispose stops listening and disposes the player', () async {
    await effect.dispose();
    expect(player.log, ['dispose']);
  });
}
