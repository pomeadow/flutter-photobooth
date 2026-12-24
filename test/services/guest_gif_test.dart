import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_photobooth/config/photo_filters.dart';
import 'package:flutter_photobooth/services/drive_upload_service.dart';
import 'package:flutter_photobooth/services/gif_service.dart';
import 'package:flutter_photobooth/services/guest_gifs.dart';
import 'package:flutter_photobooth/services/session_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

class FailingGifs extends GifService {
  const FailingGifs();
  @override
  Future<Uint8List> create(
    List<String> photoPaths, {
    GifOptions options = const GifOptions(),
    PhotoFilter filter = PhotoFilter.original,
  }) => Future.error(Exception('encoder crashed'));
}

/// Records each encode's look; returns a tiny fake GIF.
class RecordingGifs extends GifService {
  RecordingGifs();
  final looks = <String>[];
  @override
  Future<Uint8List> create(
    List<String> photoPaths, {
    GifOptions options = const GifOptions(),
    PhotoFilter filter = PhotoFilter.original,
  }) async {
    looks.add(filter.id);
    return Uint8List.fromList('GIF89a-${filter.id}'.codeUnits);
  }
}

class RecordingDrive implements DriveUploadService {
  final uploads = <({String name, String session, String text})>[];
  @override
  Future<DriveFolder> folder(String session) => throw UnimplementedError();
  @override
  Future<DriveFile> upload(
    Uint8List bytes, {
    required String name,
    required String session,
    required String contentType,
  }) async {
    uploads.add((
      name: name,
      session: session,
      text: String.fromCharCodes(bytes),
    ));
    throw DriveUploadException('not a real upload');
  }
}

/// GuestGifs with real files: the app shell's background GIF step.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late SessionService sessions;

  Future<List<String>> fourPhotos() async {
    final paths = <String>[];
    for (final c in const [0xFFFF0000, 0xFF00FF00, 0xFF0000FF, 0xFFFFFF00]) {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawRect(
        const Rect.fromLTWH(0, 0, 320, 180),
        Paint()..color = Color(c),
      );
      final image = await recorder.endRecording().toImage(320, 180);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      final photo = await sessions.savePhoto(
        png!.buffer.asUint8List(),
        extension: 'png',
      );
      paths.add(photo.path);
    }
    return paths;
  }

  setUp(() async {
    root = await Directory.systemTemp.createTemp('guest_gif_');
    sessions = SessionService(root: root);
  });
  tearDown(() => root.delete(recursive: true));

  List<String> gifsIn(Session s) => [
    for (final f in s.folder.listSync())
      if (f.path.endsWith('.gif')) p.basename(f.path),
  ];

  test('all 4 photos → GIF saved in the guest session', () async {
    final session = await sessions.createSession();
    final photos = await fourPhotos();

    final gif = await GuestGifs(
      photos: photos,
      session: session,
      gifs: const GifService(),
      sessions: sessions,
    ).commit(PhotoFilter.original);
    expect(String.fromCharCodes(gif!.bytes.sublist(0, 6)), 'GIF89a');
    expect(gifsIn(session), hasLength(1));
    expect(gifsIn(session).single, startsWith('animation_'));
    expect(
      p.basename(gif.file!.path),
      gifsIn(session).single,
      reason: 'returns the saved file, so Drive gets the same name',
    );
  });

  test('save failure → bytes still returned, file null', () async {
    final session = await sessions.createSession();
    // Keep the photos outside the session folder, then remove the folder so
    // the GIF can be made but not saved.
    final kept = await Directory(p.join(root.path, 'kept')).create();
    final photos = [
      for (final path in await fourPhotos())
        (await File(path).copy(p.join(kept.path, p.basename(path)))).path,
    ];
    await session.folder.delete(recursive: true);

    final gif = await GuestGifs(
      photos: photos,
      session: session,
      gifs: const GifService(),
      sessions: sessions,
    ).commit(PhotoFilter.original);
    expect(String.fromCharCodes(gif!.bytes.sublist(0, 6)), 'GIF89a');
    expect(gif.file, isNull);
  });

  test(
    'guest started over before it finished → still saved in THEIR folder',
    () async {
      final first = await sessions.createSession();
      final photos = await fourPhotos();

      final making = GuestGifs(
        photos: photos,
        session: first,
        gifs: const GifService(),
        sessions: sessions,
      ).commit(PhotoFilter.original);
      sessions.reset(); // Start Over
      await Future<void>.delayed(const Duration(seconds: 1));
      final second = await sessions.createSession(); // next guest

      await making;
      expect(gifsIn(first), hasLength(1));
      expect(gifsIn(second), isEmpty, reason: "not the next guest's folder");
    },
  );

  test(
    'encoder failure → null (share screen hides the panel), no throw',
    () async {
      final session = await sessions.createSession();
      final gif = await GuestGifs(
        photos: await fourPhotos(),
        session: session,
        gifs: const FailingGifs(),
        sessions: sessions,
      ).commit(PhotoFilter.original);
      expect(gif, isNull);
      expect(gifsIn(session), isEmpty);
    },
  );

  test('no photos or no session → null', () async {
    expect(
      await GuestGifs(
        photos: const [],
        session: await sessions.createSession(),
        gifs: const GifService(),
        sessions: sessions,
      ).commit(PhotoFilter.original),
      isNull,
    );
    expect(
      await GuestGifs(
        photos: const ['x.jpg'],
        session: null,
        gifs: const GifService(),
        sessions: sessions,
      ).commit(PhotoFilter.original),
      isNull,
    );
  });

  group('per look, committed once (step 27)', () {
    late Session session;
    late RecordingGifs gifs;
    late RecordingDrive drive;
    late GuestGifs guest;

    setUp(() async {
      session = await sessions.createSession();
      gifs = RecordingGifs();
      drive = RecordingDrive();
      guest = GuestGifs(
        gifs: gifs,
        photos: const ['a.jpg', 'b.jpg'],
        session: session,
        sessions: sessions,
        drive: drive,
      );
    });

    test(
      'each look is encoded once; back to the same look reuses it',
      () async {
        await guest.encode(PhotoFilter.warm);
        await guest.encode(PhotoFilter.warm); // Back, same look
        await guest.encode(PhotoFilter.sepia); // Back, new look
        await guest.encode(PhotoFilter.warm); // and back again
        expect(gifs.looks, ['warm', 'sepia']);
        expect(guest.encodeCount, 2);
        expect(gifsIn(session), isEmpty, reason: 'nothing saved before Print');
      },
    );

    test('commit saves + uploads only the final look, once', () async {
      await guest.encode(PhotoFilter.warm);
      await guest.encode(PhotoFilter.sepia);
      final gif = await guest.commit(PhotoFilter.sepia);
      await guest.commit(PhotoFilter.warm); // ignored: already committed

      expect(String.fromCharCodes(gif!.bytes), 'GIF89a-sepia');
      expect(gifsIn(session), [p.basename(gif.file!.path)]);
      expect(drive.uploads, hasLength(1), reason: 'upload failure is logged');
      expect(drive.uploads.single.text, 'GIF89a-sepia');
      expect(drive.uploads.single.name, p.basename(gif.file!.path));
      expect(drive.uploads.single.session, p.basename(session.folder.path));
      expect(gifs.looks, ['warm', 'sepia'], reason: 'no re-encode on commit');
    });

    test('Start Over before Print → nothing saved or uploaded', () async {
      await guest.encode(PhotoFilter.warm);
      sessions.reset();
      expect(gifsIn(session), isEmpty);
      expect(drive.uploads, isEmpty);
      expect(guest.isCommitted, isFalse);
    });

    test('the real encoder applies the look', () async {
      final photos = await fourPhotos();
      final real = GuestGifs(
        gifs: const GifService(),
        photos: photos,
        session: session,
        sessions: sessions,
      );
      final bw = await real.encode(PhotoFilter.blackAndWhite);
      final plain = await real.encode(PhotoFilter.original);
      expect(String.fromCharCodes(bw!.sublist(0, 6)), 'GIF89a');
      expect(bw, isNot(equals(plain)));
    });
  });
}
