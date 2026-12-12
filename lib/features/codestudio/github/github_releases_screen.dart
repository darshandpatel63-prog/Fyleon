import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:url_launcher/url_launcher.dart';

import '../../../shared/widgets/animations.dart';
import '../folder_picker_screen.dart';
import 'github_collab.dart';
import 'github_connection.dart';
import 'github_errors.dart';
import 'github_releases.dart';
import 'github_repos.dart';
import 'github_thread_screen.dart';

final githubReleasesProvider = Provider<GitHubReleases>((ref) => GitHubReleases(ref.read(githubApiProvider)));

/// Releases of one repository: list, create, upload files (for example the APK), download files. No banner ad here.
class GitHubReleasesScreen extends ConsumerStatefulWidget {
  const GitHubReleasesScreen({super.key, required this.repo, required this.branch});

  final GitHubRepo repo;
  final String branch;

  @override
  ConsumerState<GitHubReleasesScreen> createState() => _GitHubReleasesScreenState();
}

class _GitHubReleasesScreenState extends ConsumerState<GitHubReleasesScreen> {
  List<ReleaseInfo>? _releases;
  String? _error;
  bool _busy = false;

  GitHubReleases get _svc => ref.read(githubReleasesProvider);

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
      _releases = null;
      _error = null;
    });
    try {
      final l = await _svc.list(widget.repo);
      if (mounted) setState(() => _releases = l);
    } catch (e) {
      if (mounted) setState(() => _error = describeGitHubError(e));
    }
  }

  Future<bool> _confirm(String title, String body, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(title: Text(title), content: SingleChildScrollView(child: Text(body)), actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(action)),
        ]),
      ) ??
      false;

  Future<void> _create() async {
    if (!widget.repo.canPush) {
      _toast('You do not have write access to this repository.');
      return;
    }
    final tag = TextEditingController();
    final name = TextEditingController();
    final notes = TextEditingController();
    var draft = true;
    var pre = false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('New release'),
          content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: tag, autofocus: true, decoration: InputDecoration(labelText: 'Tag, for example v1.0.0', helperText: 'A new tag is created on branch ${widget.branch}')),
            TextField(controller: name, decoration: const InputDecoration(labelText: 'Title (optional)')),
            TextField(controller: notes, maxLines: 4, decoration: const InputDecoration(labelText: 'Release notes')),
            SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Draft'), subtitle: const Text('Only you can see it until you publish on github.com'), value: draft, onChanged: (v) => setD(() => draft = v)),
            SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Pre-release'), value: pre, onChanged: (v) => setD(() => pre = v)),
          ])),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Next'))],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    final t = tag.text.trim();
    if (!await _confirm('Create this release?', 'Repository: ${widget.repo.fullName}\nTag: $t (from branch ${widget.branch})\n${draft ? 'Draft: not public yet' : 'PUBLISHED at once: ${widget.repo.isPrivate ? 'visible to people with access' : 'visible to everyone'}'}${pre ? '\nPre-release' : ''}', 'Create')) return;
    setState(() => _busy = true);
    try {
      await _svc.create(widget.repo, tag: t, target: widget.branch, name: name.text.trim(), body: notes.text, draft: draft, prerelease: pre);
      _toast('Release created.');
      await _load();
    } catch (e) {
      _toast(describeGitHubError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _upload(ReleaseInfo rel) async {
    PlatformFile? picked;
    try {
      picked = await FilePicker.pickFile();
    } catch (_) {
      _toast('Could not open the file picker.');
      return;
    }
    final path = picked?.path;
    if (path == null || !mounted) return;
    final f = File(path);
    final size = await f.length();
    if (size > 100 * 1024 * 1024) {
      _toast('That file is over 100 MB. The app uploads files up to 100 MB.');
      return;
    }
    final name = p.basename(path);
    if (!await _confirm('Upload to ${rel.tag}?', 'File: $name (${(size / 1024).round()} KB)\nRelease: ${rel.name.isEmpty ? rel.tag : rel.name}\nRepository: ${widget.repo.fullName}', 'Upload') || !mounted) return;
    setState(() => _busy = true);
    try {
      await _svc.uploadAsset(widget.repo, rel, name, await f.readAsBytes());
      _toast('Uploaded $name');
      await _load();
    } catch (e) {
      _toast(describeGitHubError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _download(AssetInfo a) async {
    final dir = await Navigator.of(context).push<String>(fadeSlideRoute(const FolderPickerScreen(title: 'Save the file into this folder')));
    if (dir == null || !mounted) return;
    var out = p.join(dir, a.name);
    var i = 2;
    while (File(out).existsSync()) {
      out = p.join(dir, '${p.basenameWithoutExtension(a.name)} ($i)${p.extension(a.name)}');
      i++;
    }
    if (!await _confirm('Download file?', '${a.name} (${(a.size / 1024).round()} KB) will be saved as\n$out', 'Download') || !mounted) return;
    setState(() => _busy = true);
    try {
      await File(out).writeAsBytes(await _svc.downloadAsset(widget.repo, a.id));
      _toast('Saved ${p.basename(out)}');
    } catch (e) {
      _toast(describeGitHubError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = _releases;
    return Scaffold(
      appBar: AppBar(title: Text('Releases - ${widget.repo.name}', maxLines: 1, overflow: TextOverflow.ellipsis), actions: [IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh_rounded), onPressed: _load)]),
      floatingActionButton: FloatingActionButton.extended(onPressed: _busy ? null : _create, icon: const Icon(Icons.add_rounded), label: const Text('New release')),
      body: SafeArea(
        child: _error != null
            ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center)))
            : list == null
                ? const Center(child: CircularProgressIndicator())
                : Column(children: [
                    if (_busy) const LinearProgressIndicator(minHeight: 3),
                    Expanded(
                      child: list.isEmpty
                          ? const Center(child: Text('No releases yet.'))
                          : ListView(padding: const EdgeInsets.only(bottom: 90), children: [
                              for (final r in list)
                                ExpansionTile(
                                  leading: Icon(r.draft ? Icons.edit_note_rounded : (r.prerelease ? Icons.science_outlined : Icons.rocket_launch_outlined)),
                                  title: Text(r.name.isEmpty ? r.tag : r.name),
                                  subtitle: Text('${r.tag}${r.draft ? ' - draft' : ''}${r.prerelease ? ' - pre-release' : ''} - ${r.createdAt.split('T').first}'),
                                  children: [
                                    if (r.body.isNotEmpty) Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 8), child: Align(alignment: Alignment.centerLeft, child: SelectableText(r.body))),
                                    for (final a in r.assets)
                                      ListTile(dense: true, leading: const Icon(Icons.attach_file_rounded), title: Text(a.name), subtitle: Text('${(a.size / 1024).round()} KB - ${a.downloads} downloads'), trailing: IconButton(icon: const Icon(Icons.download_rounded), onPressed: _busy ? null : () => _download(a))),
                                    Wrap(spacing: 8, children: [
                                      TextButton.icon(onPressed: _busy ? null : () => _upload(r), icon: const Icon(Icons.upload_file_rounded), label: const Text('Upload a file')),
                                      TextButton.icon(onPressed: () => launchUrl(Uri.parse(r.url), mode: LaunchMode.externalApplication), icon: const Icon(Icons.open_in_new_rounded), label: const Text('Open on github.com')),
                                    ]),
                                  ],
                                ),
                            ]),
                    ),
                  ]),
      ),
    );
  }
}

/// Read-only: checks of the latest commit, deployments and environments. No banner ad here.
class GitHubStatusScreen extends ConsumerStatefulWidget {
  const GitHubStatusScreen({super.key, required this.repo, required this.branch});

  final GitHubRepo repo;
  final String branch;

  @override
  ConsumerState<GitHubStatusScreen> createState() => _GitHubStatusScreenState();
}

class _GitHubStatusScreenState extends ConsumerState<GitHubStatusScreen> {
  ChecksSummary? _checks;
  List<DeploymentInfo>? _deployments;
  List<String> _envs = const [];
  final _notes = <String>[];
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loaded = false;
      _notes.clear();
    });
    final collab = ref.read(githubCollabProvider);
    final rel = ref.read(githubReleasesProvider);
    try {
      final head = await ref.read(githubReposProvider).branchHead(widget.repo, widget.branch);
      if (head != null) _checks = await collab.checks(widget.repo, head);
    } catch (e) {
      _notes.add('Checks: ${describeGitHubError(e)}');
    }
    try {
      _deployments = await rel.deployments(widget.repo);
    } catch (e) {
      _notes.add('Deployments: ${describeGitHubError(e)}');
    }
    try {
      _envs = await rel.environments(widget.repo);
    } catch (e) {
      _notes.add('Environments: ${describeGitHubError(e)}');
    }
    if (mounted) setState(() => _loaded = true);
  }

  @override
  Widget build(BuildContext context) {
    final c = _checks;
    return Scaffold(
      appBar: AppBar(title: Text('Status - ${widget.repo.name}', maxLines: 1, overflow: TextOverflow.ellipsis), actions: [IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh_rounded), onPressed: _load)]),
      body: SafeArea(
        child: !_loaded
            ? const Center(child: CircularProgressIndicator())
            : ListView(padding: const EdgeInsets.all(16), children: [
                Text('Checks on ${widget.branch}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                if (c == null) const Text('No information.') else ...[Text(c.state.name), for (final l in c.lines.take(15)) Text('  $l', style: const TextStyle(fontSize: 12))],
                const SizedBox(height: 16),
                const Text('Deployments', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                if (_deployments == null || _deployments!.isEmpty) const Text('None.'),
                for (final d in _deployments ?? const <DeploymentInfo>[]) ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: const Icon(Icons.cloud_upload_outlined), title: Text('${d.environment} - ${d.state ?? 'no status'}'), subtitle: Text('${d.ref} ${d.sha.length >= 7 ? d.sha.substring(0, 7) : d.sha} - ${d.createdAt.split('T').first}')),
                const SizedBox(height: 16),
                const Text('Environments', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                Text(_envs.isEmpty ? 'None.' : _envs.join(', ')),
                if (_notes.isNotEmpty) ...[const SizedBox(height: 16), const Text('Not available', style: TextStyle(fontWeight: FontWeight.w800)), for (final n in _notes) Text(n, style: const TextStyle(fontSize: 12))],
              ]),
      ),
    );
  }
}
