import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'project_tree.dart';

class SearchHit {
  const SearchHit(this.path, this.line, this.text);

  final String path;

  /// 1-based line number.
  final int line;
  final String text;
}

/// Finds a text in the files of a project. Runs ONLY when the user taps search (no index, nothing in the background).
/// Limits keep a phone responsive: ignored folders, files over 1.5 MB, binary files, max [maxHits] results.
Future<List<SearchHit>> searchProject(
  String root,
  String query, {
  bool caseSensitive = false,
  int maxHits = 200,
  int maxFiles = 3000,
  bool Function()? cancelled,
}) async {
  final q = query.trim();
  if (q.isEmpty) return const [];
  final needle = caseSensitive ? q : q.toLowerCase();
  final hits = <SearchHit>[];
  var files = 0;

  Future<void> walk(Directory dir) async {
    if (hits.length >= maxHits || files >= maxFiles) return;
    List<FileSystemEntity> items;
    try {
      items = await dir.list(followLinks: false).toList();
    } catch (_) {
      return;
    }
    items.sort((a, b) => a.path.compareTo(b.path));
    for (final e in items) {
      if (cancelled?.call() ?? false) return;
      if (hits.length >= maxHits || files >= maxFiles) return;
      final name = p.basename(e.path);
      if (isIgnoredName(name)) continue;
      if (e is Directory) {
        await walk(e);
      } else if (e is File) {
        if (!isEditableName(name)) continue;
        files++;
        try {
          if (await e.length() > 1536 * 1024) continue;
          final bytes = await e.readAsBytes();
          final head = bytes.length > 4000 ? bytes.sublist(0, 4000) : bytes;
          if (head.contains(0)) continue;
          final lines = const LineSplitter().convert(utf8.decode(bytes, allowMalformed: true));
          for (var i = 0; i < lines.length; i++) {
            final hay = caseSensitive ? lines[i] : lines[i].toLowerCase();
            if (hay.contains(needle)) {
              final t = lines[i].trim();
              hits.add(SearchHit(e.path, i + 1, t.length > 160 ? t.substring(0, 160) : t));
              if (hits.length >= maxHits) return;
            }
          }
        } catch (_) {}
      }
      if (files % 40 == 0) await Future<void>.delayed(Duration.zero); // let the UI breathe
    }
  }

  await walk(Directory(root));
  return hits;
}
