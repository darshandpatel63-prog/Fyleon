import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import 'github_backup_plan.dart';

class LocalScan {
  const LocalScan(this.files, this.skipped);

  /// relative path ("/" separators) -> bytes of the files that MAY be uploaded
  final Map<String, Uint8List> files;
  final List<SkippedFile> skipped;
}

/// Reads a project folder for a backup. Top-level with one argument so it can run in `compute`.
/// Secret and generated files are not even read (see [backupExclusionReason]). Throws [BackupPlanError] when too big.
LocalScan scanFolderForBackup(String root) {
  final files = <String, Uint8List>{};
  final skipped = <SkippedFile>[];
  var total = 0;
  var seen = 0;

  void walk(Directory d) {
    List<FileSystemEntity> items;
    try {
      items = d.listSync(followLinks: false);
    } catch (_) {
      return;
    }
    items.sort((a, b) => a.path.compareTo(b.path));
    for (final e in items) {
      final rel = p.relative(e.path, from: root).replaceAll('\\', '/');
      if (e is Directory) {
        final why = backupExclusionReason('$rel/x', 0);
        if (why != null) {
          skipped.add(SkippedFile('$rel/', why));
        } else {
          walk(e);
        }
      } else if (e is File) {
        if (++seen > 3000) throw const BackupPlanError('This folder has more than 3000 files. Back up a smaller folder, or use a ZIP.');
        final size = e.lengthSync();
        final why = backupExclusionReason(rel, size);
        if (why != null) {
          skipped.add(SkippedFile(rel, why));
          continue;
        }
        total += size;
        if (total > maxBackupTotalBytes * 2) throw const BackupPlanError('This folder is bigger than 120 MB. Back up a smaller folder, or use a ZIP.');
        files[rel] = e.readAsBytesSync();
      }
    }
  }

  walk(Directory(root));
  return LocalScan(files, skipped);
}
