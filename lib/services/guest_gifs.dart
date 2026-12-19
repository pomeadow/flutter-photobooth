import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../config/photo_filters.dart';
import 'drive_upload_service.dart';
import 'gif_service.dart';
import 'session_service.dart';

/// A made GIF: its [bytes], and the [file] it was saved as (null if saving
/// failed). The Drive upload reuses the saved file's name.
typedef GuestGif = ({Uint8List bytes, File? file});

/// One guest's GIF, from all their [photos] (step 27).
///
/// - [encode] makes the GIF in a colour look, in the background. Each look is
///   encoded at most once, so a guest who goes back to the Look screen and
///   keeps their look costs nothing; a changed look starts a new encode.
/// - [commit] saves the final look's GIF into [session] and uploads it to
///   Drive. It happens once (on Print), so only the GIF that matches the
///   print reaches the folder and Drive.
///
/// Never throws: a GIF that can't be made is null (the share screen hides
/// it); a save or upload failure is only logged.
class GuestGifs {
  GuestGifs({
    required this.gifs,
    required this.photos,
    required this.session,
    required this.sessions,
    this.drive,
  });

  final GifService gifs;

  /// All the guest's photos (not just the selection), oldest first.
  final List<String> photos;

  /// The session the photos came from. Saving goes here even if the guest
  /// has started over by then.
  final Session? session;
  final SessionService sessions;

  /// Null = Drive off.
  final DriveUploadService? drive;

  final Map<String, Future<Uint8List?>> _encodes = {};
  Future<GuestGif?>? _committed;

  /// How many encodes were started (one per distinct look).
  int get encodeCount => _encodes.length;

  bool get isCommitted => _committed != null;

  /// The GIF bytes in [look]; null if it can't be made.
  Future<Uint8List?> encode(PhotoFilter look) =>
      _encodes.putIfAbsent(look.id, () => _encode(look));

  /// Saves (and uploads) the GIF in [look]. Only the first call does
  /// anything; later calls return the first result.
  Future<GuestGif?> commit(PhotoFilter look) => _committed ??= _commit(look);

  Future<Uint8List?> _encode(PhotoFilter look) async {
    if (photos.isEmpty) return null;
    try {
      return await gifs.create(photos, filter: look);
    } catch (error) {
      debugPrint('GIF could not be made: $error');
      return null;
    }
  }

  Future<GuestGif?> _commit(PhotoFilter look) async {
    final session = this.session;
    if (session == null) return null;
    final bytes = await encode(look);
    if (bytes == null) return null;
    File? file;
    try {
      file = await sessions.saveGif(bytes, session: session);
    } catch (error) {
      debugPrint('GIF could not be saved: $error');
    }
    final drive = this.drive;
    if (drive != null) {
      final folder = p.basename(session.folder.path); // session_YYYYmmdd_…
      try {
        await drive.upload(
          bytes,
          // Same name as on disk; the session time if it couldn't be saved.
          name: file == null
              ? 'animation_${folder.substring(8)}.gif'
              : p.basename(file.path),
          session: folder,
          contentType: 'image/gif',
        );
      } catch (error) {
        debugPrint('GIF upload failed: $error');
      }
    }
    return (bytes: bytes, file: file);
  }
}
