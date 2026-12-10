import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../../editor/code_tools.dart';
import '../core/project_tree.dart';
import '../zipws/zip_workspace.dart';

/// Bug reporter (pure Dart, tested in test/session43_test.dart). It uses simple checks, NOT a compiler:
/// it finds typical mistakes fast (broken JSON, unbalanced brackets, missing closing tags, Python indentation,
/// YAML tabs / duplicate keys, merge-conflict markers, broken local links) and says so. It never changes files.

class FileProblems {
  const FileProblems(this.path, this.problems);

  /// Path relative to the project (or ZIP), always with "/".
  final String path;
  final List<Problem> problems;

  int get errors => problems.where((x) => x.error).length;
  int get warnings => problems.length - errors;
}

class ProjectReport {
  const ProjectReport(this.files, {required this.scanned, this.truncated = false});

  final List<FileProblems> files;

  /// Number of text files that were checked.
  final int scanned;

  /// true when the scan stopped at a limit (file count), so more problems may exist.
  final bool truncated;

  int get errors => files.fold(0, (a, f) => a + f.errors);
  int get warnings => files.fold(0, (a, f) => a + f.warnings);
  bool get clean => files.isEmpty;

  FileProblems? of(String path) => files.where((f) => f.path == path).firstOrNull;
}

const maxScanFiles = 2000;
const maxScanFileBytes = 400 * 1024;

// ------------------------------------------------------------------ per file

final _linkAttr = RegExp(r'''(?:src|href)\s*=\s*["']([^"']+)["']''', caseSensitive: false);
final _cssUrl = RegExp(r'''url\(\s*["']?([^"')]+)["']?\s*\)''', caseSensitive: false);

/// Normalised project-relative path a local link points to, or null when it is not a local file link
/// (web address, anchor, mailto, data, template code ...). Returns '' when it points outside the project.
String? resolveLocalLink(String link, String fromFileRel) {
  var l = link.trim();
  if (l.isEmpty || l.startsWith('#')) return null;
  final lower = l.toLowerCase();
  if (RegExp(r'^[a-z][a-z0-9+.\-]*:').hasMatch(lower) || l.startsWith('//')) return null; // http:, mailto:, data:, javascript: ...
  if (l.contains('{{') || l.contains('<%') || l.contains(r'${') || l.contains('{%')) return null; // template code
  final cut = l.indexOf(RegExp(r'[?#]'));
  if (cut >= 0) l = l.substring(0, cut);
  if (l.isEmpty) return null;
  try {
    l = Uri.decodeComponent(l);
  } catch (_) {}
  final String joined = l.startsWith('/') ? l.substring(1) : p.posix.join(p.posix.dirname(fromFileRel), l);
  final n = p.posix.normalize(joined);
  if (n == '..' || n.startsWith('../')) return '';
  return n == '.' ? 'index.html' : n;
}

List<Problem> _brokenLinks(String text, String rel, String ext, bool Function(String) exists) {
  final out = <Problem>[];
  final isCss = ext == 'css' || ext == 'scss';
  final isHtml = ext == 'html' || ext == 'htm';
  if (!isCss && !isHtml) return out;
  final lines = text.split('\n');
  for (var i = 0; i < lines.length && out.length < 40; i++) {
    final re = isCss ? _cssUrl : _linkAttr;
    for (final m in re.allMatches(lines[i])) {
      final target = resolveLocalLink(m.group(1)!, rel);
      if (target == null) continue;
      if (target.isEmpty) {
        out.add(Problem(i + 1, m.start + 1, 'Link points outside the project: ${m.group(1)}', error: false));
        continue;
      }
      final trimmed = target.endsWith('/') ? target.substring(0, target.length - 1) : target;
      if (!exists(trimmed) && !exists('$trimmed/index.html')) {
        out.add(Problem(i + 1, m.start + 1, 'File not found: ${m.group(1)}', error: false));
      }
    }
  }
  return out;
}

List<Problem> _conflictMarkers(String text) {
  final out = <Problem>[];
  final lines = text.split('\n');
  for (var i = 0; i < lines.length && out.length < 10; i++) {
    final l = lines[i];
    if (l.startsWith('<<<<<<< ') || l == '<<<<<<<' || l.startsWith('>>>>>>> ') || l == '>>>>>>>') {
      out.add(Problem(i + 1, 1, 'Merge conflict marker left in the file', error: true));
    }
  }
  return out;
}

/// Basic YAML checks: tab indentation (error), duplicate keys in the same mapping (warning).
/// With [workflow] true (a GitHub Actions file) it also needs top-level "on" and "jobs".
List<Problem> lintYaml(String text, {bool workflow = false}) {
  final out = <Problem>[];
  final lines = text.split('\n');
  final scopes = <_Scope>[];
  final top = <String>{};
  int? blockIndent; // inside a | or > block scalar: lines are plain text
  final keyRe = RegExp(r'''^(?:"([^"]+)"|'([^']+)'|([^\s#'"\-\[\]{}][^:#]*?|-[^\s:][^:#]*?)):(?:\s|$)''');

  for (var i = 0; i < lines.length; i++) {
    final raw = lines[i].endsWith('\r') ? lines[i].substring(0, lines[i].length - 1) : lines[i];
    if (raw.trim().isEmpty || raw.trimLeft().startsWith('#')) continue;
    final lead = RegExp(r'^[ \t]*').stringMatch(raw) ?? '';
    if (lead.contains('\t')) {
      out.add(Problem(i + 1, 1, 'YAML must be indented with spaces, not tabs', error: true));
      continue;
    }
    final indent = lead.length;
    if (blockIndent != null) {
      if (indent > blockIndent) continue;
      blockIndent = null;
    }
    var content = raw.substring(indent);
    if (content.startsWith('---') || content.startsWith('...')) {
      scopes.clear();
      continue;
    }
    var keyIndent = indent;
    var isItem = false;
    while (content.startsWith('- ') || content == '-') {
      isItem = true;
      final rest = content.length > 1 ? content.substring(1) : '';
      final skip = rest.length - rest.trimLeft().length;
      keyIndent += 1 + skip;
      content = rest.trimLeft();
      if (content.isEmpty) break;
    }
    if (isItem) {
      scopes.removeWhere((s) => s.indent >= keyIndent); // a new list item starts a new mapping
    }
    final m = keyRe.firstMatch(content);
    if (m == null) continue;
    final key = (m.group(1) ?? m.group(2) ?? m.group(3) ?? '').trim();
    while (scopes.isNotEmpty && scopes.last.indent > keyIndent) {
      scopes.removeLast();
    }
    if (scopes.isEmpty || scopes.last.indent < keyIndent) scopes.add(_Scope(keyIndent));
    final scope = scopes.last;
    final seenAt = scope.keys[key];
    if (seenAt != null) {
      out.add(Problem(i + 1, keyIndent + 1, 'Duplicate key "$key" (first on line $seenAt); the last one wins', error: false));
    } else {
      scope.keys[key] = i + 1;
    }
    if (keyIndent == 0 && !isItem) top.add(key);
    final after = content.substring(m.end).trim();
    if (RegExp(r'^[|>][+\-0-9]*$').hasMatch(after)) blockIndent = indent;
  }
  if (workflow) {
    if (!top.contains('on') && !top.contains('true')) out.add(const Problem(1, 1, 'A GitHub workflow needs a top-level "on:" (when it runs)', error: true));
    if (!top.contains('jobs')) out.add(const Problem(1, 1, 'A GitHub workflow needs a top-level "jobs:"', error: true));
  }
  return out;
}

class _Scope {
  _Scope(this.indent);

  final int indent;
  final Map<String, int> keys = {};
}

/// All checks for one text file. [relPath] is project-relative with "/". [exists] answers "does this project path exist?".
List<Problem> lintFile(String relPath, String text, {required bool Function(String) exists}) {
  final ext = p.posix.extension(relPath).replaceFirst('.', '').toLowerCase();
  final out = <Problem>[
    ...lintText(text, ext),
    ..._conflictMarkers(text),
    if (ext == 'yaml' || ext == 'yml') ...lintYaml(text, workflow: relPath.startsWith('.github/workflows/')),
    ..._brokenLinks(text, relPath, ext, exists),
  ];
  out.sort((a, b) => a.line != b.line ? a.line.compareTo(b.line) : a.col.compareTo(b.col));
  return out.take(100).toList();
}

// ------------------------------------------------------------------ whole project / ZIP

/// Checks many texts. [texts] = relative path -> content. Files without problems are not listed. Worst files first.
ProjectReport scanTexts(Map<String, String> texts, {required bool Function(String) exists, bool truncated = false}) {
  final files = <FileProblems>[];
  for (final e in texts.entries) {
    final probs = lintFile(e.key, e.value, exists: exists);
    if (probs.isNotEmpty) files.add(FileProblems(e.key, probs));
  }
  files.sort((a, b) {
    if (a.errors != b.errors) return b.errors.compareTo(a.errors);
    if (a.warnings != b.warnings) return b.warnings.compareTo(a.warnings);
    return a.path.compareTo(b.path);
  });
  return ProjectReport(files, scanned: texts.length, truncated: truncated);
}

/// Scans a project folder on disk. Top-level with one argument so it can run in `compute`.
ProjectReport scanProjectOnDisk(String root) {
  final texts = <String, String>{};
  var truncated = false;

  void walk(Directory d) {
    if (truncated) return;
    List<FileSystemEntity> items;
    try {
      items = d.listSync(followLinks: false)..sort((a, b) => a.path.compareTo(b.path));
    } catch (_) {
      return;
    }
    for (final e in items) {
      if (truncated) return;
      final name = p.basename(e.path);
      if (isIgnoredName(name)) continue;
      if (e is Directory) {
        walk(e);
      } else if (e is File && isEditableName(name)) {
        try {
          if (e.lengthSync() > maxScanFileBytes) continue;
          if (texts.length >= maxScanFiles) {
            truncated = true;
            return;
          }
          final bytes = e.readAsBytesSync();
          final head = bytes.length > 4000 ? bytes.sublist(0, 4000) : bytes;
          if (head.contains(0)) continue;
          texts[p.relative(e.path, from: root).replaceAll('\\', '/')] = const Utf8Decoder(allowMalformed: true).convert(bytes);
        } catch (_) {}
      }
    }
  }

  walk(Directory(root));
  bool exists(String rel) => FileSystemEntity.typeSync(p.join(root, rel)) != FileSystemEntityType.notFound;
  return scanTexts(texts, exists: exists, truncated: truncated);
}

/// Scans the CURRENT (unsaved) state of a ZIP workspace.
ProjectReport scanZipWorkspace(ZipWorkspace ws) {
  final texts = <String, String>{};
  var truncated = false;
  for (final path in ws.filePaths) {
    if (!isEditableName(p.posix.basename(path))) continue;
    final bytes = ws.read(path)!;
    if (bytes.length > maxScanFileBytes) continue;
    if (texts.length >= maxScanFiles) {
      truncated = true;
      break;
    }
    final head = bytes.length > 4000 ? bytes.sublist(0, 4000) : bytes;
    if (head.contains(0)) continue;
    texts[path] = const Utf8Decoder(allowMalformed: true).convert(bytes);
  }
  final all = <String>{...ws.filePaths, ...ws.dirPaths};
  return scanTexts(texts, exists: all.contains, truncated: truncated);
}
