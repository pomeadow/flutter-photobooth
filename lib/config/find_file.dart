import 'dart:io';

/// The file at [parts] (folders, then the file name) inside [dir], or null.
/// Capitals don't matter (`Background.PNG` for `background.png`): iPads
/// treat them as different names, Macs and Windows usually don't. An exact
/// name wins over one that differs in capitals.
String? findFile(Directory dir, List<String> parts) {
  final path = _find(dir, parts);
  return path != null && File(path).existsSync() ? path : null;
}

/// Like [findFile], for a folder [name] directly inside [dir].
Directory? findFolder(Directory dir, String name) {
  final path = _find(dir, [name]);
  return path != null && Directory(path).existsSync() ? Directory(path) : null;
}

String? _find(Directory dir, List<String> parts) {
  var path = dir.path;
  for (final part in parts) {
    final exact = '$path${Platform.pathSeparator}$part';
    if (FileSystemEntity.typeSync(exact) != FileSystemEntityType.notFound) {
      path = exact;
      continue;
    }
    try {
      final matches = [
        for (final e in Directory(path).listSync())
          if (e.path.split(RegExp(r'[/\\]')).last.toLowerCase() ==
              part.toLowerCase())
            e.path,
      ]..sort();
      if (matches.isEmpty) return null;
      path = matches.first;
    } on FileSystemException {
      return null; // no such folder, or not readable
    }
  }
  return path;
}
