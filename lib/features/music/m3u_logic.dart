import 'package:path/path.dart' as p;

/// Session 32: M3U playlist files (export / import), pure Dart, unit tested. M3U is the plain-text playlist format that many
/// players understand (one file path per line, "#" lines are comments).

/// A file name that is safe on every phone: forbidden characters become "_", empty becomes "playlist".
String safeFileName(String name) {
  final t = name.replaceAll(RegExp(r'[\\/:*?"<>|\r\n\t]'), '_').trim();
  final cut = t.length > 60 ? t.substring(0, 60).trim() : t;
  return cut.isEmpty || cut == '.' || cut == '..' ? 'playlist' : cut;
}

/// The text of an extended M3U file for [paths] (absolute file paths).
String buildM3u(String name, List<String> paths) {
  final b = StringBuffer('#EXTM3U\n#PLAYLIST:${name.replaceAll(RegExp(r'[\r\n]'), ' ').trim()}\n');
  for (final path in paths) {
    b.write('#EXTINF:-1,${p.basenameWithoutExtension(path)}\n$path\n');
  }
  return b.toString();
}

class M3uResult {
  const M3uResult(this.paths, this.name, this.skipped);

  /// Absolute file paths in the order of the file, without duplicates.
  final List<String> paths;

  /// From a "#PLAYLIST:" line, or null.
  final String? name;

  /// Entries that cannot be songs on this phone (web streams, broken lines).
  final int skipped;
}

final _driveLetter = RegExp(r'^[A-Za-z]:[\\/]');

/// Reads an M3U / M3U8 text. Relative entries are resolved against [baseDir]; "file://" addresses are decoded; web streams are
/// skipped; Windows paths (C:\Music\a.mp3) can not exist here, so only their file name is looked up in [baseDir].
M3uResult parseM3u(String text, String baseDir) {
  String? name;
  var skipped = 0;
  final out = <String>[];
  final seen = <String>{};
  for (final raw in text.replaceAll('\uFEFF', '').split(RegExp(r'\r?\n'))) {
    final line = raw.trim();
    if (line.isEmpty) continue;
    if (line.startsWith('#')) {
      if (line.toUpperCase().startsWith('#PLAYLIST:')) {
        final n = line.substring(10).trim();
        if (n.isNotEmpty) name = n;
      }
      continue;
    }
    String path;
    final lower = line.toLowerCase();
    if (lower.startsWith('http://') || lower.startsWith('https://') || lower.startsWith('rtsp://') || lower.startsWith('mms://')) {
      skipped++;
      continue;
    }
    try {
      if (lower.startsWith('file://')) {
        path = Uri.parse(line).toFilePath();
      } else if (_driveLetter.hasMatch(line)) {
        path = p.join(baseDir, line.split(RegExp(r'[\\/]')).last);
      } else {
        final l = line.replaceAll('\\', '/');
        path = l.startsWith('/') ? l : p.join(baseDir, l);
      }
    } catch (_) {
      skipped++;
      continue;
    }
    path = p.normalize(path);
    if (seen.add(path)) out.add(path);
  }
  return M3uResult(out, name, skipped);
}
