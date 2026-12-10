import 'dart:io';

import 'package:path/path.dart' as p;

/// Folders that are hidden in the project explorer and skipped by search (big, generated, or private).
const projectIgnoredNames = <String>{
  '.git',
  'node_modules',
  '.dart_tool',
  'build',
  '.gradle',
  '.idea',
  '.FyleonTrash',
  '__pycache__',
  '.DS_Store',
};

bool isIgnoredName(String name) => projectIgnoredNames.contains(name);

/// One row of the project explorer.
class ProjectNode {
  const ProjectNode({required this.path, required this.name, required this.isDir, required this.size});

  final String path;
  final String name;
  final bool isDir;
  final int size;
}

/// Sort: folders first, then files, each A-Z (case-insensitive). Pure and tested.
int compareNodes(ProjectNode a, ProjectNode b) {
  if (a.isDir != b.isDir) return a.isDir ? -1 : 1;
  return a.name.toLowerCase().compareTo(b.name.toLowerCase());
}

/// Lists ONE folder (lazy: the explorer opens folders one at a time, nothing scans the whole project).
Future<List<ProjectNode>> listFolder(String dir, {bool showHidden = false}) async {
  final out = <ProjectNode>[];
  await for (final e in Directory(dir).list(followLinks: false)) {
    final name = p.basename(e.path);
    if (isIgnoredName(name)) continue;
    if (!showHidden && name.startsWith('.') && name != '.fyleon') continue;
    final isDir = e is Directory;
    var size = 0;
    if (e is File) {
      try {
        size = e.lengthSync();
      } catch (_) {}
    }
    out.add(ProjectNode(path: e.path, name: name, isDir: isDir, size: size));
  }
  out.sort(compareNodes);
  return out;
}

/// Files with these extensions are opened in the editor; everything else opens in its normal Fyleon viewer.
const editableExtensions = <String>{
  'txt', 'md', 'markdown', 'json', 'yaml', 'yml', 'xml', 'html', 'htm', 'css', 'scss', 'js', 'mjs', 'ts', 'tsx', 'jsx',
  'dart', 'py', 'java', 'kt', 'kts', 'c', 'h', 'cpp', 'hpp', 'cs', 'go', 'rs', 'rb', 'php', 'sh', 'bat', 'sql', 'gradle',
  'properties', 'toml', 'ini', 'cfg', 'csv', 'svg', 'gitignore', 'env', 'lock', 'log', 'swift', 'lua',
};

bool isEditableName(String fileName) {
  final base = fileName.toLowerCase();
  final ext = p.extension(base).replaceFirst('.', '');
  if (ext.isEmpty) {
    // dotfiles like .gitignore and files without extension (Makefile, LICENSE)
    return base.startsWith('.') || const {'makefile', 'license', 'readme', 'dockerfile'}.contains(base);
  }
  return editableExtensions.contains(ext);
}

/// Where a project lives is only valid if it is an existing folder.
bool isProjectFolder(String path) => FileSystemEntity.isDirectorySync(path);
