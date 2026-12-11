import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// Pure backup / upload planning (no network, no Flutter). Tested in test/session47_test.dart.
/// Nothing is uploaded by this file: it only decides WHAT would change, so the user can see it first.

/// Git's own id of a file's content: sha1("blob <size>\0" + bytes). Same as GitHub's blob sha, so local files can be
/// compared with the remote tree WITHOUT uploading anything.
String gitBlobSha(List<int> bytes) {
  final header = 'blob ${bytes.length}\u0000'.codeUnits;
  return sha1.convert([...header, ...bytes]).toString();
}

const maxBackupFiles = 300; // one commit; keeps the number of API calls reasonable
const maxBackupFileBytes = 25 * 1024 * 1024;
const maxBackupTotalBytes = 60 * 1024 * 1024;

/// Why a local file is NOT uploaded (null = it may be uploaded). Secrets and generated folders never leave the phone.
String? backupExclusionReason(String relPath, int size) {
  final path = relPath.replaceAll('\\', '/');
  final parts = path.split('/');
  final name = parts.last.toLowerCase();
  const skipDirs = {'.git', 'node_modules', '.dart_tool', 'build', '.gradle', '.idea', '.FyleonTrash', '__pycache__'};
  if (parts.take(parts.length - 1).any(skipDirs.contains)) return 'generated or private folder';
  if (name == '.ds_store') return 'system file';
  if (name == '.env' || name.startsWith('.env.')) return 'may contain secrets (.env)';
  const secretExt = ['.jks', '.keystore', '.pem', '.p12', '.pfx', '.key', '.secret', '.token'];
  if (secretExt.any(name.endsWith)) return 'key or secret file';
  if (name == 'key.properties' || name == 'keystore.properties' || name == 'token.json' || name == 'tokens.json' || name == 'local.properties') return 'may contain secrets';
  if (path.contains('.fyleon/forge/config/secrets')) return 'Forge secrets';
  if (size > maxBackupFileBytes) return 'larger than 25 MB';
  return null;
}

class RemoteBlob {
  const RemoteBlob(this.path, this.sha);

  final String path;
  final String sha;
}

class SkippedFile {
  const SkippedFile(this.path, this.reason);

  final String path;
  final String reason;
}

/// What an upload would do. [removedOnRemote] files exist only on GitHub: they are LEFT ALONE (this plan never deletes).
class BackupPlan {
  const BackupPlan({required this.added, required this.modified, required this.unchanged, required this.skipped, required this.remoteOnly, required this.changedBytes});

  final List<String> added;
  final List<String> modified;
  final List<String> unchanged;
  final List<SkippedFile> skipped;
  final List<String> remoteOnly;
  final int changedBytes;

  List<String> get changes => [...added, ...modified];
  bool get nothingToDo => changes.isEmpty;
}

class BackupPlanError implements Exception {
  const BackupPlanError(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Compares local files (relative path -> bytes) with the remote tree of the target branch.
/// Throws [BackupPlanError] when the project is too big for one in-app commit.
BackupPlan planBackup(Map<String, Uint8List> local, List<RemoteBlob> remote) {
  final remoteByPath = {for (final r in remote) r.path: r.sha};
  final added = <String>[];
  final modified = <String>[];
  final unchanged = <String>[];
  final skipped = <SkippedFile>[];
  var bytes = 0;
  final paths = local.keys.toList()..sort();
  for (final path in paths) {
    final data = local[path]!;
    final why = backupExclusionReason(path, data.length);
    if (why != null) {
      skipped.add(SkippedFile(path, why));
      continue;
    }
    final remoteSha = remoteByPath[path];
    if (remoteSha == null) {
      added.add(path);
      bytes += data.length;
    } else if (remoteSha != gitBlobSha(data)) {
      modified.add(path);
      bytes += data.length;
    } else {
      unchanged.add(path);
    }
  }
  if (added.length + modified.length > maxBackupFiles) {
    throw const BackupPlanError('Too many changed files for one backup (limit 300). Back up a smaller folder, or use a ZIP.');
  }
  if (bytes > maxBackupTotalBytes) throw const BackupPlanError('The changed files are bigger than 60 MB in total. Back up a smaller folder, or use a ZIP.');
  final localPaths = local.keys.toSet();
  final remoteOnly = remoteByPath.keys.where((p) => !localPaths.contains(p)).toList()..sort();
  return BackupPlan(added: added, modified: modified, unchanged: unchanged, skipped: skipped, remoteOnly: remoteOnly, changedBytes: bytes);
}

/// Suggested name of the backup branch for a project folder name.
String backupBranchName(String projectName) {
  final clean = projectName.toLowerCase().replaceAll(RegExp(r'[^a-z0-9._-]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '');
  return 'fyleon-backup/${clean.isEmpty ? 'project' : clean}';
}
