import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

class HistoryEntry {
  const HistoryEntry({required this.path, required this.time, required this.size});

  final String path;
  final DateTime time;
  final int size;
}

/// Local history of edited files: before every save the previous saved text is kept (last [keep] versions per file).
/// Stored in the app's own folder, NOT inside the project, so it never pollutes the project or its backups.
/// Nothing runs in the background: it only works when the user saves.
class LocalHistory {
  LocalHistory(this.base, {this.keep = 20, DateTime Function()? now}) : _now = now ?? DateTime.now;

  final Directory base;
  final int keep;
  final DateTime Function() _now;

  Directory _dirFor(String filePath) => Directory(p.join(base.path, sha1.convert(utf8.encode(filePath)).toString()));

  /// Saves [text] as a version. Returns false when it equals the newest version (no duplicates) or is empty.
  Future<bool> snapshot(String filePath, String text) async {
    if (text.isEmpty) return false;
    final dir = _dirFor(filePath);
    await dir.create(recursive: true);
    final existing = await list(filePath);
    if (existing.isNotEmpty && await File(existing.first.path).readAsString() == text) return false;
    var stamp = _now().microsecondsSinceEpoch;
    if (existing.isNotEmpty) {
      final last = existing.first.time.microsecondsSinceEpoch;
      if (stamp <= last) stamp = last + 1; // keep order even when two saves happen in the same microsecond
    }
    await File(p.join(dir.path, '$stamp.txt')).writeAsString(text);
    final all = await list(filePath);
    for (final old in all.skip(keep)) {
      try {
        await File(old.path).delete();
      } catch (_) {}
    }
    return true;
  }

  /// Newest first.
  Future<List<HistoryEntry>> list(String filePath) async {
    final dir = _dirFor(filePath);
    if (!await dir.exists()) return const [];
    final out = <HistoryEntry>[];
    await for (final e in dir.list(followLinks: false)) {
      if (e is! File || !e.path.endsWith('.txt')) continue;
      final micros = int.tryParse(p.basenameWithoutExtension(e.path));
      if (micros == null) continue;
      out.add(HistoryEntry(path: e.path, time: DateTime.fromMicrosecondsSinceEpoch(micros), size: await e.length()));
    }
    out.sort((a, b) => b.time.compareTo(a.time));
    return out;
  }

  Future<String> read(HistoryEntry e) => File(e.path).readAsString();
}
