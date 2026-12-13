import 'dart:collection';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:path/path.dart' as p;

import '../../../core/utils/archive_utils.dart';

/// ZIP virtual workspace (pure Dart, no Flutter widgets): the archive is read into memory, edited there, and written
/// back SAFELY (temp file -> verify -> optional protected backup -> atomic replace). The original is never touched
/// until the new file has been checked. Tested in test/session42_test.dart.

const zipWorkspaceMaxFileBytes = 80 * 1024 * 1024;
const zipWorkspaceMaxTotalBytes = 200 * 1024 * 1024;
const zipWorkspaceMaxEntries = 20000;

/// Returns the clean entry name, or null when it is not safe (absolute, "..", drive letter, empty, control characters).
String? cleanZipName(String raw) {
  var n = raw.replaceAll('\\', '/');
  final isDir = n.endsWith('/');
  while (n.startsWith('./')) {
    n = n.substring(2);
  }
  final parts = n.split('/').where((s) => s.isNotEmpty).toList();
  if (parts.isEmpty) return null;
  if (n.startsWith('/')) return null;
  if (parts.first.length >= 2 && parts.first[1] == ':') return null;
  for (final s in parts) {
    if (s == '..' || s == '.') return null;
    if (s.codeUnits.any((c) => c < 32)) return null;
  }
  return parts.join('/') + (isDir ? '/' : '');
}

/// Plain data (safe to send out of an isolate): parallel lists, directories end with "/".
class ZipSnapshot {
  ZipSnapshot(this.names, this.data);

  final List<String> names;
  final List<Uint8List> data;
}

/// Reads a ZIP from disk. Throws [FormatException] with a plain message when it cannot be edited safely.
/// Run it with `compute` on a phone (big files).
ZipSnapshot loadZipSnapshot(String path) {
  final file = File(path);
  if (file.lengthSync() > zipWorkspaceMaxFileBytes) {
    throw const FormatException('This ZIP is too big to edit inside the app (limit 80 MB). You can still extract it.');
  }
  final raw = file.readAsBytesSync();
  // The decoder returns an EMPTY archive for garbage; saving that would replace the user's file with an empty ZIP.
  if (raw.length < 22 || raw[0] != 0x50 || raw[1] != 0x4B) {
    throw const FormatException('This file is not a ZIP file (or it is damaged). Nothing was changed.');
  }
  final archive = ZipDecoder().decodeBytes(raw);
  if (archive.files.isEmpty && raw.length > 22) {
    throw const FormatException('This ZIP could not be read (it may be damaged or use a feature the app does not support). Nothing was changed.');
  }
  if (archive.files.length > zipWorkspaceMaxEntries) {
    throw const FormatException('This ZIP has too many entries to edit inside the app (limit 20000).');
  }
  final names = <String>[];
  final data = <Uint8List>[];
  final seen = <String>{};
  var total = 0;
  for (final f in archive.files) {
    final isDir = f.name.endsWith('/') || !f.isFile;
    final clean = cleanZipName(f.name);
    if (clean == null) {
      throw FormatException('This ZIP contains an unsafe entry name (${f.name}). Editing is refused so nothing is lost; you can still extract it.');
    }
    final name = isDir && !clean.endsWith('/') ? '$clean/' : clean;
    if (!seen.add(name)) {
      throw FormatException('This ZIP contains the same entry twice ($name). Editing is refused so nothing is lost.');
    }
    final bytes = isDir ? Uint8List(0) : Uint8List.fromList(archiveFileBytes(f));
    total += bytes.length;
    if (total > zipWorkspaceMaxTotalBytes) {
      throw const FormatException('The content of this ZIP is too big to edit inside the app (limit 200 MB).');
    }
    names.add(name);
    data.add(bytes);
  }
  return ZipSnapshot(names, data);
}

enum ZipChange { none, added, modified }

class ZipNode {
  const ZipNode({required this.name, required this.path, required this.isDir, required this.size, required this.change});

  final String name;

  /// Full path inside the ZIP (folders end with "/").
  final String path;
  final bool isDir;
  final int size;
  final ZipChange change;
}

class ZipChangeSummary {
  const ZipChangeSummary(this.added, this.modified, this.deleted);

  final List<String> added;
  final List<String> modified;
  final List<String> deleted;

  bool get isEmpty => added.isEmpty && modified.isEmpty && deleted.isEmpty;

  String get text => '${added.length} added, ${modified.length} changed, ${deleted.length} deleted';
}

/// The editable in-memory view of a ZIP.
class ZipWorkspace {
  ZipWorkspace(ZipSnapshot s) {
    for (var i = 0; i < s.names.length; i++) {
      final n = s.names[i];
      if (n.endsWith('/')) {
        _dirs.add(n.substring(0, n.length - 1));
      } else {
        _files[n] = s.data[i];
        _original[n] = s.data[i];
      }
    }
  }

  final LinkedHashMap<String, Uint8List> _files = LinkedHashMap();
  final Map<String, Uint8List> _original = {};
  final Set<String> _dirs = {}; // explicit folders, no trailing slash

  Iterable<String> get filePaths => _files.keys;

  /// Folders that exist: explicit ones plus the parents of every file.
  Set<String> get dirPaths {
    final out = <String>{..._dirs};
    for (final f in _files.keys) {
      var d = p.posix.dirname(f);
      while (d != '.' && d.isNotEmpty && out.add(d)) {
        d = p.posix.dirname(d);
      }
    }
    return out;
  }

  bool exists(String path) => _files.containsKey(path) || dirPaths.contains(path);

  Uint8List? read(String path) => _files[path];

  ZipChange changeOf(String path) {
    final cur = _files[path];
    if (cur == null) return ZipChange.none;
    final orig = _original[path];
    if (orig == null) return ZipChange.added;
    return identical(orig, cur) || listEquals(orig, cur) ? ZipChange.none : ZipChange.modified;
  }

  /// Direct children of [dir] ("" = top, or "a/b" without trailing slash): folders first, then files, A-Z.
  List<ZipNode> children(String dir) {
    final prefix = dir.isEmpty ? '' : '$dir/';
    final folders = <String>{};
    for (final d in dirPaths) {
      if (d.startsWith(prefix) && !d.substring(prefix.length).contains('/') && d.length > prefix.length) folders.add(d);
    }
    final out = <ZipNode>[
      for (final d in folders) ZipNode(name: d.substring(prefix.length), path: d, isDir: true, size: 0, change: ZipChange.none),
    ];
    final files = <ZipNode>[];
    for (final e in _files.entries) {
      if (e.key.startsWith(prefix) && !e.key.substring(prefix.length).contains('/')) {
        files.add(ZipNode(name: e.key.substring(prefix.length), path: e.key, isDir: false, size: e.value.length, change: changeOf(e.key)));
      }
    }
    int byName(ZipNode a, ZipNode b) => a.name.toLowerCase().compareTo(b.name.toLowerCase());
    out.sort(byName);
    files.sort(byName);
    return [...out, ...files];
  }

  String _checked(String path) {
    final c = cleanZipName(path);
    if (c == null || c.endsWith('/')) throw FormatException('"$path" is not a valid name inside a ZIP.');
    return c;
  }

  void write(String path, List<int> bytes) {
    final name = _checked(path);
    if (dirPaths.contains(name)) throw FormatException('"$name" is a folder.');
    // a file may not sit where a parent folder name is a file
    var d = p.posix.dirname(name);
    while (d != '.' && d.isNotEmpty) {
      if (_files.containsKey(d)) throw FormatException('"$d" is a file, not a folder.');
      d = p.posix.dirname(d);
    }
    _files[name] = Uint8List.fromList(bytes);
  }

  void makeDir(String path) {
    final c = cleanZipName(path.endsWith('/') ? path : '$path/');
    if (c == null) throw FormatException('"$path" is not a valid folder name.');
    final name = c.substring(0, c.length - 1);
    if (_files.containsKey(name)) throw FormatException('"$name" is a file.');
    _dirs.add(name);
  }

  /// Deletes a file, or a folder with everything inside.
  void delete(String path) {
    if (_files.remove(path) != null) return;
    final prefix = '$path/';
    _files.removeWhere((k, _) => k.startsWith(prefix));
    _dirs.removeWhere((d) => d == path || d.startsWith(prefix));
  }

  /// Renames or moves a file or folder. Fails when the target already exists.
  void rename(String from, String to) {
    final target = cleanZipName(to);
    if (target == null) throw FormatException('"$to" is not a valid name inside a ZIP.');
    final t = target.endsWith('/') ? target.substring(0, target.length - 1) : target;
    if (t == from) return;
    if (exists(t)) throw FormatException('"$t" already exists.');
    if (_files.containsKey(from)) {
      final bytes = _files[from]!;
      write(t, bytes); // validates the new name first, so a bad name never loses the file
      _files.remove(from);
      // keep "modified" detection against the original of the old name: a moved file counts as added + deleted
      return;
    }
    final prefix = '$from/';
    if (t.startsWith(prefix)) throw const FormatException('A folder cannot be moved into itself.');
    final moved = <String, Uint8List>{for (final e in _files.entries) if (e.key.startsWith(prefix)) e.key: e.value};
    final dirs = _dirs.where((d) => d == from || d.startsWith(prefix)).toList();
    if (moved.isEmpty && dirs.isEmpty) throw FormatException('"$from" does not exist.');
    moved.keys.forEach(_files.remove);
    _dirs.removeAll(dirs);
    for (final e in moved.entries) {
      _files['$t/${e.key.substring(prefix.length)}'] = e.value;
    }
    for (final d in dirs) {
      _dirs.add(d == from ? t : '$t/${d.substring(prefix.length)}');
    }
  }

  ZipChangeSummary summary() {
    final added = <String>[];
    final modified = <String>[];
    for (final k in _files.keys) {
      switch (changeOf(k)) {
        case ZipChange.added:
          added.add(k);
        case ZipChange.modified:
          modified.add(k);
        case ZipChange.none:
          break;
      }
    }
    final deleted = _original.keys.where((k) => !_files.containsKey(k)).toList();
    return ZipChangeSummary(added, modified, deleted);
  }

  bool get hasChanges => !summary().isEmpty;

  /// Entries in the order they will be written: original order first, then new ones; folders end with "/".
  ZipSnapshot toSnapshot() {
    final names = <String>[];
    final data = <Uint8List>[];
    final emptyDirs = {..._dirs}..removeWhere((d) => _files.keys.any((f) => f.startsWith('$d/')));
    for (final d in emptyDirs) {
      names.add('$d/');
      data.add(Uint8List(0));
    }
    for (final e in _files.entries) {
      names.add(e.key);
      data.add(e.value);
    }
    return ZipSnapshot(names, data);
  }

  /// Writes every file of the current state under [dir] (never outside it). Returns the number of files.
  int extractTo(String dir) {
    var n = 0;
    Directory(dir).createSync(recursive: true);
    for (final d in dirPaths) {
      Directory(_safeJoin(dir, d)).createSync(recursive: true);
    }
    for (final e in _files.entries) {
      final out = _safeJoin(dir, e.key);
      Directory(p.dirname(out)).createSync(recursive: true);
      File(out).writeAsBytesSync(e.value);
      n++;
    }
    return n;
  }
}

String _safeJoin(String root, String name) {
  final full = p.normalize(p.join(root, name));
  if (!(p.isWithin(root, full) || p.equals(root, full))) throw const FormatException('Unsafe path inside the ZIP.');
  return full;
}

/// Encodes entries into ZIP bytes (top-level so it can run in `compute`).
Uint8List encodeZip(ZipSnapshot s) {
  final archive = Archive();
  for (var i = 0; i < s.names.length; i++) {
    archive.addFile(ArchiveFile(s.names[i], s.data[i].length, s.data[i]));
  }
  final dynamic encoded = ZipEncoder().encode(archive);
  if (encoded == null) throw const FormatException('Could not create the ZIP.');
  return Uint8List.fromList((encoded as List).cast<int>());
}

/// Decodes [bytes] again and compares every file with [expected]. Returns null when all is identical, else a message.
String? verifyZipBytes(Uint8List bytes, ZipSnapshot expected) {
  try {
    final archive = ZipDecoder().decodeBytes(bytes);
    final got = <String, List<int>>{};
    for (final f in archive.files) {
      if (f.name.endsWith('/') || !f.isFile) continue;
      got[f.name] = archiveFileBytes(f);
    }
    var files = 0;
    for (var i = 0; i < expected.names.length; i++) {
      final n = expected.names[i];
      if (n.endsWith('/')) continue;
      files++;
      final g = got[n];
      if (g == null) return 'Check failed: "$n" is missing in the new ZIP.';
      if (!listEquals(g, expected.data[i])) return 'Check failed: "$n" differs in the new ZIP.';
    }
    if (got.length != files) return 'Check failed: the new ZIP has a different number of files.';
    return null;
  } catch (e) {
    return 'Check failed: the new ZIP cannot be read again.';
  }
}

/// SAFE save over the same file: temp file in the same folder -> check -> optional protected backup -> atomic rename.
/// If anything fails the original ZIP is left exactly as it was and the temp file is removed.
/// Returns the backup path ('' when no backup was requested).
Future<String> saveZipInPlace(String zipPath, Uint8List bytes, ZipSnapshot expected, {String? backupDir, DateTime? now}) async {
  final problem = verifyZipBytes(bytes, expected);
  if (problem != null) throw FormatException(problem);
  final tmp = File('$zipPath.fyleon-tmp');
  try {
    await tmp.writeAsBytes(bytes, flush: true);
    if (await tmp.length() != bytes.length) throw const FormatException('The new ZIP was not written completely.');
    var backup = '';
    if (backupDir != null) {
      final t = (now ?? DateTime.now());
      String two(int v) => v.toString().padLeft(2, '0');
      final stamp = '${t.year}${two(t.month)}${two(t.day)}-${two(t.hour)}${two(t.minute)}${two(t.second)}';
      await Directory(backupDir).create(recursive: true);
      backup = p.join(backupDir, '${p.basenameWithoutExtension(zipPath)}.$stamp.bak.zip');
      await File(zipPath).copy(backup);
      if (await File(backup).length() != await File(zipPath).length()) throw const FormatException('The backup copy is incomplete. Nothing was changed.');
    }
    await tmp.rename(zipPath);
    return backup;
  } finally {
    if (await tmp.exists()) {
      try {
        await tmp.delete();
      } catch (_) {}
    }
  }
}

/// Saves as a NEW file. Refuses to overwrite an existing file.
Future<void> saveZipAs(String newPath, Uint8List bytes, ZipSnapshot expected) async {
  final problem = verifyZipBytes(bytes, expected);
  if (problem != null) throw FormatException(problem);
  if (await File(newPath).exists()) throw const FormatException('A file with that name already exists.');
  final tmp = File('$newPath.fyleon-tmp');
  try {
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename(newPath);
  } finally {
    if (await tmp.exists()) {
      try {
        await tmp.delete();
      } catch (_) {}
    }
  }
}
