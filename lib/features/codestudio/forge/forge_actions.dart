import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:path/path.dart' as p;

import '../github/github_backup_plan.dart';
import '../zipws/zip_workspace.dart';
import 'forge_github.dart' show githubForgeActions;
import 'forge_model.dart';

/// Fyleon Actions (local part): ready-made steps for Forge workflows. Each action works ONLY inside the workspace folder,
/// never reads secret files into archives, and says in its declaration whether it writes. The runner checks the permissions.

class ForgeActionError implements Exception {
  const ForgeActionError(this.message);

  final String message;

  @override
  String toString() => message;
}

/// What GitHub-connected actions may do. The real implementation lives next to the GitHub code (github_forge_bridge.dart); tests use a fake.
/// Every method works on repositories the Fyleon GitHub App can see, and none of them runs unless the workflow has
/// "permissions: { github: read | write }" and the user confirmed the run.
abstract class ForgeGitHub {
  bool get connected;

  /// Uploads the project folder [sourceAbs] as ONE commit on [branch] (created if missing). Returns a short summary.
  Future<Map<String, String>> backup({required String repo, required String branch, required String sourceAbs, required String message, required void Function(String) log});

  Future<Map<String, String>> dispatch({required String repo, required String workflow, required String ref, required Map<String, String> inputs});

  /// status: queued | in_progress | completed; conclusion: success | failure | ... (null while running)
  Future<({String status, String? conclusion, String url})> runStatus({required String repo, required String runId});

  Future<String> downloadArtifact({required String repo, required String runId, required String name, required String outputAbs});

  Future<Map<String, String>> repoStatus({required String repo});

  Future<Map<String, String>> createRelease({required String repo, required String tag, required String target, required String name, required String notes, required bool draft, String? assetAbs});

  Future<Map<String, String>> createIssue({required String repo, required String title, required String body});
}

Future<void> _defaultSleep(Duration d) => Future<void>.delayed(d);

class ForgeActionCall {
  ForgeActionCall({required this.args, required this.workspace, required this.permissions, required this.log, required this.now, this.github, this.githubWritesConfirmed = false, this.cancelled, this.sleep = _defaultSleep});

  /// Replaceable in tests so waiting is instant.
  final Future<void> Function(Duration) sleep;

  /// null when GitHub is not connected.
  final ForgeGitHub? github;

  /// true only when the user pressed Run in the dialog that listed the GitHub steps.
  final bool githubWritesConfirmed;
  final bool Function()? cancelled;

  final Map<String, String> args;
  final String workspace;
  final ForgePermissions permissions;
  final void Function(String) log;
  final DateTime Function() now;

  String arg(String key, {String? fallback}) {
    final v = args[key];
    if (v != null && v.isNotEmpty) return v;
    if (fallback != null) return fallback;
    throw ForgeActionError('The input "$key" is required.');
  }

  bool flag(String key) => args[key] == 'true';
}

abstract class ForgeAction {
  /// Like "fyleon/zip-create@v1".
  String get id;
  String get summary;

  /// Inputs in plain words, for the docs / UI: "name - what it does (default)".
  List<String> get inputsHelp;

  /// true = writes files, needs "workspace: read-write".
  bool get writes;

  /// null = a local action. 'read' / 'write' = talks to GitHub and needs "permissions: { github: ... }". Shown as GITHUB in the log.
  String? get githubLevel => null;

  Future<Map<String, String>> run(ForgeActionCall call);
}

/// [rel] inside [workspace] as an absolute path. Throws when it points outside (absolute paths, "..").
String resolveInside(String workspace, String rel) {
  if (rel.isEmpty) return p.normalize(workspace);
  if (p.isAbsolute(rel) || rel.startsWith('/') || rel.startsWith('\\') || RegExp(r'^[A-Za-z]:').hasMatch(rel)) {
    throw ForgeActionError('"$rel" is outside the project. Use a path inside the project folder.');
  }
  final full = p.normalize(p.join(workspace, rel));
  if (!(p.isWithin(workspace, full) || p.equals(workspace, full))) throw ForgeActionError('"$rel" is outside the project. Use a path inside the project folder.');
  return full;
}

class _Collected {
  _Collected(this.files, this.bytes);

  final Map<String, Uint8List> files; // relative to the collected root, "/" separators
  final int bytes;
}

const _forgeOwnDirs = ['.fyleon/forge/artifacts', '.fyleon/forge/logs', '.fyleon/forge/state', '.fyleon/forge/cache'];

/// Files under [rootPath] (a folder or one file) that may be packed: no secrets, no generated folders, no Forge outputs.
_Collected _collect(String rootPath, String workspace, {String? exceptAbs, int maxFiles = 3000, int maxBytes = maxBackupTotalBytes}) {
  final out = <String, Uint8List>{};
  var total = 0;
  bool skippedByForge(String abs) {
    final rel = p.relative(abs, from: workspace).replaceAll('\\', '/');
    return _forgeOwnDirs.any((d) => rel == d || rel.startsWith('$d/'));
  }

  void add(File f, String rel) {
    if (exceptAbs != null && p.equals(f.path, exceptAbs)) return;
    if (backupExclusionReason(rel, 0) != null) return;
    final size = f.lengthSync();
    if (backupExclusionReason(rel, size) != null) return;
    if (out.length >= maxFiles) throw ForgeActionError('More than $maxFiles files. Use a smaller folder.');
    total += size;
    if (total > maxBytes) throw ForgeActionError('The files are bigger than ${maxBytes ~/ (1024 * 1024)} MB in total. Use a smaller folder.');
    out[rel] = f.readAsBytesSync();
  }

  if (FileSystemEntity.isFileSync(rootPath)) {
    add(File(rootPath), p.basename(rootPath));
  } else {
    void walk(Directory d) {
      List<FileSystemEntity> items;
      try {
        items = d.listSync(followLinks: false)..sort((a, b) => a.path.compareTo(b.path));
      } catch (_) {
        return;
      }
      for (final e in items) {
        final rel = p.relative(e.path, from: rootPath).replaceAll('\\', '/');
        if (e is Directory) {
          if (backupExclusionReason('$rel/x', 0) != null || skippedByForge(e.path)) continue;
          walk(e);
        } else if (e is File) {
          add(e, rel);
        }
      }
    }

    if (!Directory(rootPath).existsSync()) throw ForgeActionError('"${p.relative(rootPath, from: workspace)}" does not exist.');
    walk(Directory(rootPath));
  }
  return _Collected(out, total);
}

Future<void> _writeAtomic(String path, List<int> bytes) async {
  await Directory(p.dirname(path)).create(recursive: true);
  final tmp = File('$path.fyleon-tmp');
  try {
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename(path);
  } finally {
    if (await tmp.exists()) {
      try {
        await tmp.delete();
      } catch (_) {}
    }
  }
}

String _stamp(DateTime t) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${t.year}${two(t.month)}${two(t.day)}-${two(t.hour)}${two(t.minute)}${two(t.second)}';
}

Future<Map<String, String>> _zipTo(ForgeActionCall c, String sourceAbs, String outAbs) async {
  final col = _collect(sourceAbs, c.workspace, exceptAbs: outAbs);
  if (col.files.isEmpty) throw const ForgeActionError('There is nothing to put into the ZIP.');
  final names = col.files.keys.toList()..sort();
  final snap = ZipSnapshot(names, [for (final n in names) col.files[n]!]);
  final bytes = await compute(encodeZip, snap);
  final problem = verifyZipBytes(bytes, snap);
  if (problem != null) throw ForgeActionError(problem);
  await _writeAtomic(outAbs, bytes);
  c.log('ZIP written: ${p.relative(outAbs, from: c.workspace)} (${names.length} files, ${(bytes.length / 1024).round()} KB)');
  return {'path': p.relative(outAbs, from: c.workspace).replaceAll('\\', '/'), 'files': '${names.length}', 'bytes': '${bytes.length}'};
}

// ---------------------------------------------------------------------------------------------------------------------

class ChecksumAction extends ForgeAction {
  @override
  String get id => 'fyleon/checksum@v1';
  @override
  String get summary => 'SHA-256 of every file (secrets and generated folders are skipped).';
  @override
  List<String> get inputsHelp => ['path - folder or file (default ".")', 'output - write the list to this file (needs workspace: read-write)'];
  @override
  bool get writes => false; // only when "output" is given; checked at run time

  @override
  Future<Map<String, String>> run(ForgeActionCall c) async {
    final src = resolveInside(c.workspace, c.arg('path', fallback: '.'));
    final col = _collect(src, c.workspace, maxBytes: 200 * 1024 * 1024);
    final lines = <String>[];
    for (final n in (col.files.keys.toList()..sort())) {
      lines.add('${sha256.convert(col.files[n]!)}  $n');
    }
    final text = '${lines.join('\n')}\n';
    final digest = sha256.convert(utf8.encode(text)).toString();
    final out = c.args['output'];
    if (out != null && out.isNotEmpty) {
      if (!c.permissions.canWrite) throw const ForgeActionError('Writing the checksum file needs "permissions: { workspace: read-write }".');
      await _writeAtomic(resolveInside(c.workspace, out), utf8.encode(text));
      c.log('Checksum list written: $out');
    }
    c.log('Checksummed ${lines.length} files. Overall: $digest');
    return {'count': '${lines.length}', 'digest': digest};
  }
}

class ZipCreateAction extends ForgeAction {
  @override
  String get id => 'fyleon/zip-create@v1';
  @override
  String get summary => 'Packs a folder into a ZIP (checked by reading it again).';
  @override
  List<String> get inputsHelp => ['source - folder or file (default ".")', 'output - ZIP file to create, for example build/app.zip (required)', 'overwrite - "true" to replace an existing ZIP'];
  @override
  bool get writes => true;

  @override
  Future<Map<String, String>> run(ForgeActionCall c) async {
    final out = c.arg('output');
    if (!out.toLowerCase().endsWith('.zip')) throw const ForgeActionError('"output" must end with .zip');
    final outAbs = resolveInside(c.workspace, out);
    if (File(outAbs).existsSync() && !c.flag('overwrite')) throw ForgeActionError('"$out" already exists. Add "overwrite: true" to replace it.');
    return _zipTo(c, resolveInside(c.workspace, c.arg('source', fallback: '.')), outAbs);
  }
}

class ZipValidateAction extends ForgeAction {
  @override
  String get id => 'fyleon/zip-validate@v1';
  @override
  String get summary => 'Checks that a ZIP can be read completely and has safe entry names.';
  @override
  List<String> get inputsHelp => ['path - the ZIP file (required)'];
  @override
  bool get writes => false;

  @override
  Future<Map<String, String>> run(ForgeActionCall c) async {
    final path = resolveInside(c.workspace, c.arg('path'));
    if (!File(path).existsSync()) throw ForgeActionError('"${c.args['path']}" does not exist.');
    try {
      final snap = await compute(loadZipSnapshot, path);
      final files = snap.names.where((n) => !n.endsWith('/')).length;
      c.log('ZIP is valid: $files files.');
      return {'entries': '${snap.names.length}', 'files': '$files'};
    } on FormatException catch (e) {
      throw ForgeActionError('The ZIP is not valid: ${e.message}');
    } catch (_) {
      throw const ForgeActionError('The ZIP could not be read (damaged file?).');
    }
  }
}

class BackupLocalAction extends ForgeAction {
  @override
  String get id => 'fyleon/backup-local@v1';
  @override
  String get summary => 'Makes a dated ZIP backup of a folder inside the project (default .fyleon/forge/artifacts/backups).';
  @override
  List<String> get inputsHelp => ['source - folder (default ".")', 'target - folder for the backup (default ".fyleon/forge/artifacts/backups")', 'name - file name start (default: project folder name)'];
  @override
  bool get writes => true;

  @override
  Future<Map<String, String>> run(ForgeActionCall c) async {
    final target = resolveInside(c.workspace, c.arg('target', fallback: '.fyleon/forge/artifacts/backups'));
    final name = c.arg('name', fallback: p.basename(c.workspace)).replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '-');
    final out = p.join(target, '$name-${_stamp(c.now())}.zip');
    return _zipTo(c, resolveInside(c.workspace, c.arg('source', fallback: '.')), out);
  }
}

class ValidateJsonAction extends ForgeAction {
  @override
  String get id => 'fyleon/validate-json@v1';
  @override
  String get summary => 'Finds JSON files that cannot be parsed.';
  @override
  List<String> get inputsHelp => ['path - folder or file (default ".")'];
  @override
  bool get writes => false;

  @override
  Future<Map<String, String>> run(ForgeActionCall c) async {
    final src = resolveInside(c.workspace, c.arg('path', fallback: '.'));
    final col = _collect(src, c.workspace, maxBytes: 100 * 1024 * 1024);
    final bad = <String>[];
    var checked = 0;
    for (final e in col.files.entries) {
      if (!e.key.toLowerCase().endsWith('.json')) continue;
      checked++;
      try {
        jsonDecode(utf8.decode(e.value));
      } catch (err) {
        bad.add('${e.key}: ${err is FormatException ? err.message : 'not valid JSON'}');
      }
    }
    if (bad.isNotEmpty) throw ForgeActionError('${bad.length} JSON file(s) are broken:\n${bad.take(15).join('\n')}');
    c.log('All $checked JSON files are valid.');
    return {'checked': '$checked'};
  }
}

class FileCopyAction extends ForgeAction {
  @override
  String get id => 'fyleon/file-copy@v1';
  @override
  String get summary => 'Copies one file inside the project (never secret files).';
  @override
  List<String> get inputsHelp => ['from - file to copy (required)', 'to - new file path (required)', 'overwrite - "true" to replace an existing file'];
  @override
  bool get writes => true;

  @override
  Future<Map<String, String>> run(ForgeActionCall c) async {
    final from = resolveInside(c.workspace, c.arg('from'));
    final to = resolveInside(c.workspace, c.arg('to'));
    if (!File(from).existsSync()) throw ForgeActionError('"${c.args['from']}" is not a file.');
    final rel = p.relative(from, from: c.workspace).replaceAll('\\', '/');
    final why = backupExclusionReason(rel, File(from).lengthSync());
    if (why != null) throw ForgeActionError('This file is not copied ($why).');
    if (File(to).existsSync() && !c.flag('overwrite')) throw ForgeActionError('"${c.args['to']}" already exists. Add "overwrite: true" to replace it.');
    await _writeAtomic(to, await File(from).readAsBytes());
    c.log('Copied ${c.args['from']} -> ${c.args['to']}');
    return {'path': p.relative(to, from: c.workspace).replaceAll('\\', '/')};
  }
}

class ForgeRegistry {
  ForgeRegistry(Iterable<ForgeAction> actions) : _byId = {for (final a in actions) a.id: a};

  final Map<String, ForgeAction> _byId;

  ForgeAction? find(String id) => _byId[id];
  Set<String> get ids => _byId.keys.toSet();
  List<ForgeAction> get all => _byId.values.toList()..sort((a, b) => a.id.compareTo(b.id));
}

ForgeRegistry defaultForgeRegistry() => ForgeRegistry([ChecksumAction(), ZipCreateAction(), ZipValidateAction(), BackupLocalAction(), ValidateJsonAction(), FileCopyAction(), ...githubForgeActions()]);
