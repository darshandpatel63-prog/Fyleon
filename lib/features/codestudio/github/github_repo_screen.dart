import 'dart:io';

import 'package:flutter/foundation.dart' show compute, listEquals;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../shared/widgets/animations.dart';
import '../../editor/editor_screen.dart';
import '../core/project_store.dart';
import '../folder_picker_screen.dart';
import 'github_actions_screen.dart';
import 'github_backup_plan.dart';
import 'github_collab_screen.dart';
import 'github_backup_scan.dart';
import 'github_connection.dart';
import 'github_errors.dart';
import 'github_releases_screen.dart';
import 'github_repos.dart';

/// One repository: browse files, edit + commit a file, upload a project folder (backup) to a branch, download, history.
/// Every change shows what will happen first and asks. No banner ad here.
class GitHubRepoScreen extends ConsumerStatefulWidget {
  const GitHubRepoScreen({super.key, required this.repo});

  final GitHubRepo repo;

  @override
  ConsumerState<GitHubRepoScreen> createState() => _GitHubRepoScreenState();
}

class _GitHubRepoScreenState extends ConsumerState<GitHubRepoScreen> {
  late String _branch = widget.repo.defaultBranch;
  String _dir = '';
  List<RepoEntry>? _entries;
  String? _error;
  bool _busy = false;

  GitHubRepos get _svc => ref.read(githubReposProvider);

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _toast(String m) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  Future<void> _load() async {
    setState(() {
      _entries = null;
      _error = null;
    });
    try {
      final e = await _svc.listFolder(widget.repo, _dir, _branch);
      if (mounted) setState(() => _entries = e);
    } catch (e) {
      if (mounted) setState(() => _error = describeGitHubError(e));
    }
  }

  Future<String?> _ask(String title, String label, {String initial = ''}) {
    final c = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(controller: c, autofocus: true, decoration: InputDecoration(labelText: label)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('OK')),
        ],
      ),
    );
  }

  Future<bool> _confirm(String title, String body, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: SingleChildScrollView(child: Text(body)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(action)),
          ],
        ),
      ) ??
      false;

  // ------------------------------------------------------------ open + edit + commit ONE file

  Future<void> _openFile(RepoEntry e) async {
    if (e.size > 1024 * 1024) {
      _toast('This file is over 1 MB. Download the repository to work with it.');
      return;
    }
    setState(() => _busy = true);
    try {
      final f = await _svc.readFile(widget.repo, e.path, _branch);
      final tmpDir = await getTemporaryDirectory();
      final tmp = File(p.join(tmpDir.path, 'ghedit', '${widget.repo.id}', e.path));
      await tmp.parent.create(recursive: true);
      await tmp.writeAsBytes(f.bytes);
      if (!mounted) return;
      setState(() => _busy = false);
      await Navigator.of(context).push(fadeSlideRoute(EditorScreen(path: tmp.path)));
      if (!mounted) return;
      final after = await tmp.readAsBytes();
      try {
        await tmp.delete();
      } catch (_) {}
      if (listEquals(after, f.bytes)) return;
      await _commitFile(e.path, after, f.sha);
    } catch (err) {
      _toast(describeGitHubError(err));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _commitFile(String path, List<int> bytes, String sha) async {
    if (!widget.repo.canPush) {
      _toast('You do not have write access to this repository.');
      return;
    }
    final msg = await _ask('Commit change', 'Message for ${p.posix.basename(path)}', initial: 'Update ${p.posix.basename(path)}');
    if (msg == null || msg.trim().isEmpty || !mounted) return;
    final ok = await _confirm('Commit to GitHub?', 'File: $path\nBranch: $_branch\nRepository: ${widget.repo.fullName}\n\nOne commit with your message will be created.', 'Commit');
    if (!ok) return;
    setState(() => _busy = true);
    try {
      await _svc.writeFile(widget.repo, path, bytes, branch: _branch, message: msg.trim(), sha: sha);
      _toast('Committed.');
      await _load();
    } catch (err) {
      _toast(describeGitHubError(err));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _newFile() async {
    final name = await _ask('New file', 'Path, e.g. docs/notes.md', initial: _dir.isEmpty ? '' : '$_dir/');
    if (name == null || name.trim().isEmpty || !mounted) return;
    final path = name.trim();
    if (path.endsWith('/') || path.contains('..')) {
      _toast('That is not a valid file path.');
      return;
    }
    final ok = await _confirm('Create file on GitHub?', 'File: $path\nBranch: $_branch\nIt will be created empty (one commit). Open it afterwards to write the content.', 'Create');
    if (!ok) return;
    setState(() => _busy = true);
    try {
      await _svc.writeFile(widget.repo, path, const <int>[], branch: _branch, message: 'Add $path');
      await _load();
    } catch (err) {
      _toast(describeGitHubError(err));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ------------------------------------------------------------ branches

  Future<void> _pickBranch() async {
    try {
      final list = await _svc.branches(widget.repo);
      if (!mounted) return;
      final pick = await showModalBottomSheet<String>(
        context: context,
        showDragHandle: true,
        builder: (ctx) => SafeArea(
          child: ListView(shrinkWrap: true, children: [
            for (final b in list) ListTile(leading: Icon(b == _branch ? Icons.check_rounded : Icons.call_split_rounded), title: Text(b), onTap: () => Navigator.pop(ctx, b)),
            ListTile(leading: const Icon(Icons.add_rounded), title: const Text('New branch from this one'), onTap: () => Navigator.pop(ctx, '\u0000new')),
          ]),
        ),
      );
      if (pick == null || !mounted) return;
      if (pick == '\u0000new') {
        final name = await _ask('New branch', 'Branch name', initial: 'feature/');
        if (name == null || name.trim().isEmpty) return;
        await _svc.ensureBranch(widget.repo, name.trim(), from: _branch);
        setState(() => _branch = name.trim());
      } else {
        setState(() => _branch = pick);
      }
      _dir = '';
      await _load();
    } catch (err) {
      _toast(describeGitHubError(err));
    }
  }

  Future<void> _history() async {
    try {
      final list = await _svc.history(widget.repo, _branch);
      if (!mounted) return;
      await showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (ctx) => SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.7),
            child: ListView(shrinkWrap: true, children: [
              for (final c in list) ListTile(dense: true, leading: const Icon(Icons.commit_rounded), title: Text(c.message, maxLines: 2, overflow: TextOverflow.ellipsis), subtitle: Text('${c.sha.substring(0, 7)} - ${c.author} - ${c.date.split('T').first}')),
            ]),
          ),
        ),
      );
    } catch (err) {
      _toast(describeGitHubError(err));
    }
  }

  // ------------------------------------------------------------ upload a project folder (backup)

  Future<String?> _chooseProject() async {
    final recent = ref.read(recentProjectsProvider);
    return showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          const ListTile(title: Text('Which folder do you want to upload?', style: TextStyle(fontWeight: FontWeight.w800))),
          for (final path in recent) ListTile(leading: const Icon(Icons.folder_rounded), title: Text(projectNameOf(path)), subtitle: Text(path, maxLines: 1, overflow: TextOverflow.ellipsis), onTap: () => Navigator.pop(ctx, path)),
          ListTile(leading: const Icon(Icons.folder_open_rounded), title: const Text('Choose another folder'), onTap: () async {
            final chosen = await Navigator.of(ctx).push<String>(fadeSlideRoute(const FolderPickerScreen(title: 'Folder to upload')));
            if (ctx.mounted) Navigator.pop(ctx, chosen);
          }),
        ]),
      ),
    );
  }

  Future<void> _upload() async {
    if (!widget.repo.canPush) {
      _toast('You do not have write access to this repository.');
      return;
    }
    final root = await _chooseProject();
    if (root == null || !mounted) return;
    final suggested = backupBranchName(projectNameOf(root));
    final target = await _ask('Upload to which branch?', 'Branch (created if missing)', initial: suggested);
    if (target == null || target.trim().isEmpty || !mounted) return;
    final branch = target.trim();
    setState(() => _busy = true);
    try {
      final scan = await compute(scanFolderForBackup, root);
      final branchExists = (await _svc.branchHead(widget.repo, branch)) != null;
      // compare with the target branch; when it does not exist yet, with the branch it will be created from
      final remote = await _svc.remoteTree(widget.repo, branchExists ? branch : _branch);
      final plan = planBackup(scan.files, remote);
      if (!mounted) return;
      setState(() => _busy = false);
      final skipped = [...scan.skipped, ...plan.skipped];
      if (plan.nothingToDo) {
        await _confirm('Nothing to upload', 'Everything in ${projectNameOf(root)} is already on GitHub in the branch you chose.${skipped.isEmpty ? '' : '\n${skipped.length} file(s) are never uploaded (secrets / generated).'}', 'OK');
        return;
      }
      final lines = StringBuffer()
        ..writeln('Repository: ${widget.repo.fullName}')
        ..writeln('Branch: $branch${branchExists ? '' : ' (will be created from $_branch)'}')
        ..writeln('Folder: ${projectNameOf(root)}')
        ..writeln()
        ..writeln('${plan.added.length} new, ${plan.modified.length} changed (${(plan.changedBytes / 1024).round()} KB), ${plan.unchanged.length} already the same.')
        ..writeln('Nothing is deleted on GitHub${plan.remoteOnly.isEmpty ? '.' : ' (${plan.remoteOnly.length} file(s) exist only there and stay).'}')
        ..writeln('${skipped.length} file(s) are NOT uploaded (secrets, key files, generated folders).')
        ..writeln();
      for (final f in plan.changes.take(40)) {
        lines.writeln('${plan.added.contains(f) ? '+' : '~'} $f');
      }
      if (plan.changes.length > 40) lines.writeln('... and ${plan.changes.length - 40} more');
      final ok = await _confirm('Upload to GitHub?', lines.toString(), 'Upload ${plan.changes.length} files');
      if (!ok || !mounted) return;
      await _runUpload(branch, plan, scan);
    } catch (err) {
      _toast(describeGitHubError(err));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _runUpload(String branch, BackupPlan plan, LocalScan scan) async {
    final progress = ValueNotifier<String>('Starting...');
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => AlertDialog(content: ValueListenableBuilder<String>(valueListenable: progress, builder: (_, v, __) => Row(children: [const CircularProgressIndicator(), const SizedBox(width: 16), Expanded(child: Text(v))]))),
    );
    String? result;
    try {
      final sha = await _svc.commitFiles(
        widget.repo,
        branch: branch,
        createFrom: _branch,
        files: {for (final f in plan.changes) f: scan.files[f]!},
        message: 'Fyleon backup: ${plan.changes.length} file(s)',
        onProgress: (d, t) => progress.value = 'Uploading... $d / $t',
      );
      result = 'Uploaded ${plan.changes.length} files to $branch (${sha.substring(0, 7)}).';
    } catch (err) {
      result = describeGitHubError(err);
    }
    if (!mounted) return;
    Navigator.of(context, rootNavigator: true).pop();
    _toast(result);
    if (branch == _branch) _load();
  }

  // ------------------------------------------------------------ download

  Future<void> _download() async {
    final target = await Navigator.of(context).push<String>(fadeSlideRoute(const FolderPickerScreen(title: 'Download into this folder')));
    if (target == null || !mounted) return;
    var dir = p.join(target, widget.repo.name);
    var i = 2;
    while (Directory(dir).existsSync()) {
      dir = p.join(target, '${widget.repo.name} ($i)');
      i++;
    }
    final ok = await _confirm('Download repository?', 'Branch $_branch of ${widget.repo.fullName} will be copied into a NEW folder:\n$dir\n\nLimit: 300 files, 40 MB.', 'Download');
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    try {
      final files = await _svc.downloadAll(widget.repo, _branch);
      for (final e in files.entries) {
        final out = p.normalize(p.join(dir, e.key));
        if (!p.isWithin(dir, out)) throw const FormatException('Unsafe file path in the repository.');
        await Directory(p.dirname(out)).create(recursive: true);
        await File(out).writeAsBytes(e.value);
      }
      ref.read(recentProjectsProvider.notifier).add(dir);
      _toast('Downloaded ${files.length} files. It is now in your recent projects.');
    } catch (err) {
      _toast(err is FormatException ? err.message : describeGitHubError(err));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ------------------------------------------------------------ UI

  @override
  Widget build(BuildContext context) {
    final entries = _entries;
    return PopScope(
      canPop: _dir.isEmpty,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        _dir = p.posix.dirname(_dir) == '.' ? '' : p.posix.dirname(_dir);
        _load();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.repo.name, maxLines: 1, overflow: TextOverflow.ellipsis),
          actions: [
            IconButton(tooltip: 'Branch: $_branch', icon: const Icon(Icons.call_split_rounded), onPressed: _pickBranch),
            PopupMenuButton<String>(
              onSelected: (v) {
                switch (v) {
                  case 'new':
                    _newFile();
                  case 'upload':
                    _upload();
                  case 'download':
                    _download();
                  case 'collab':
                    Navigator.of(context).push(fadeSlideRoute(GitHubCollabScreen(repo: widget.repo, branch: _branch)));
                  case 'releases':
                    Navigator.of(context).push(fadeSlideRoute(GitHubReleasesScreen(repo: widget.repo, branch: _branch)));
                  case 'status':
                    Navigator.of(context).push(fadeSlideRoute(GitHubStatusScreen(repo: widget.repo, branch: _branch)));
                  case 'actions':
                    Navigator.of(context).push(fadeSlideRoute(GitHubActionsScreen(repo: widget.repo, branch: _branch)));
                  case 'history':
                    _history();
                  case 'web':
                    launchUrl(Uri.parse(widget.repo.htmlUrl), mode: LaunchMode.externalApplication);
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'new', child: Text('New file')),
                PopupMenuItem(value: 'upload', child: Text('Upload a project folder (backup)')),
                PopupMenuItem(value: 'download', child: Text('Download to a folder')),
                PopupMenuItem(value: 'collab', child: Text('Pull requests and issues')),
                PopupMenuItem(value: 'actions', child: Text('GitHub Actions')),
                PopupMenuItem(value: 'releases', child: Text('Releases')),
                PopupMenuItem(value: 'status', child: Text('Checks and deployments')),
                PopupMenuItem(value: 'history', child: Text('Commit history')),
                PopupMenuItem(value: 'web', child: Text('Open on github.com')),
              ],
            ),
          ],
        ),
        body: SafeArea(
          child: Column(children: [
            if (_busy) const LinearProgressIndicator(minHeight: 3),
            ListTile(dense: true, leading: const Icon(Icons.folder_open_rounded), title: Text('${widget.repo.fullName}@$_branch/$_dir'), subtitle: widget.repo.canPush ? null : const Text('Read only')),
            const Divider(height: 1),
            Expanded(
              child: _error != null
                  ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center)))
                  : entries == null
                      ? const Center(child: CircularProgressIndicator())
                      : entries.isEmpty
                          ? const Center(child: Text('This folder is empty.'))
                          : ListView.builder(
                              itemCount: entries.length,
                              itemBuilder: (ctx, i) {
                                final e = entries[i];
                                return ListTile(
                                  leading: Icon(e.isDir ? Icons.folder_rounded : Icons.description_outlined),
                                  title: Text(e.name),
                                  subtitle: e.isDir ? null : Text('${e.size} bytes'),
                                  onTap: _busy
                                      ? null
                                      : () {
                                          if (e.isDir) {
                                            _dir = e.path;
                                            _load();
                                          } else {
                                            _openFile(e);
                                          }
                                        },
                                );
                              },
                            ),
            ),
          ]),
        ),
      ),
    );
  }
}
