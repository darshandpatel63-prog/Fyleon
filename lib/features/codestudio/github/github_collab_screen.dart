import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/widgets/animations.dart';
import 'github_collab.dart';
import 'github_errors.dart';
import 'github_repos.dart';
import 'github_connection.dart';
import 'github_thread_screen.dart';

/// Pull requests and issues of one repository (lists + create). No banner ad here.
class GitHubCollabScreen extends ConsumerStatefulWidget {
  const GitHubCollabScreen({super.key, required this.repo, required this.branch});

  final GitHubRepo repo;
  final String branch;

  @override
  ConsumerState<GitHubCollabScreen> createState() => _GitHubCollabScreenState();
}

class _GitHubCollabScreenState extends ConsumerState<GitHubCollabScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 2, vsync: this)..addListener(() => setState(() {}));
  String _state = 'open';
  List<PullInfo>? _pulls;
  List<IssueInfo>? _issues;
  String? _error;
  bool _busy = false;

  GitHubCollab get _svc => ref.read(githubCollabProvider);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  void _toast(String m) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  Future<void> _load() async {
    setState(() {
      _pulls = null;
      _issues = null;
      _error = null;
    });
    try {
      final p = await _svc.pulls(widget.repo, state: _state);
      final i = await _svc.issues(widget.repo, state: _state);
      if (mounted) {
        setState(() {
          _pulls = p;
          _issues = i;
        });
      }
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

  void _open(int number, bool isPull) => Navigator.of(context).push(fadeSlideRoute(GitHubThreadScreen(repo: widget.repo, number: number, isPull: isPull))).then((_) => _load());

  // ------------------------------------------------------------ new issue

  Future<void> _newIssue() async {
    List<String> allLabels = const [];
    try {
      allLabels = await _svc.labels(widget.repo);
    } catch (_) {}
    if (!mounted) return;
    final t = TextEditingController();
    final b = TextEditingController();
    final chosen = <String>{};
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('New issue'),
          content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            TextField(controller: t, autofocus: true, decoration: const InputDecoration(labelText: 'Title')),
            TextField(controller: b, maxLines: 5, decoration: const InputDecoration(labelText: 'Description')),
            if (allLabels.isNotEmpty) ...[
              const SizedBox(height: 8),
              const Text('Labels'),
              Wrap(spacing: 6, children: [for (final l in allLabels) FilterChip(label: Text(l), selected: chosen.contains(l), onSelected: (v) => setD(() => v ? chosen.add(l) : chosen.remove(l)))]),
            ],
          ])),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Next'))],
        ),
      ),
    );
    if (ok != true || t.text.trim().isEmpty || !mounted) return;
    if (!await _confirm('Create this issue?', 'Repository: ${widget.repo.fullName}\nTitle: ${t.text.trim()}\nLabels: ${chosen.isEmpty ? 'none' : chosen.join(', ')}', 'Create')) return;
    setState(() => _busy = true);
    try {
      final issue = await _svc.createIssue(widget.repo, title: t.text.trim(), body: b.text, labels: chosen.toList());
      if (mounted) _open(issue.number, false);
    } catch (e) {
      _toast(describeGitHubError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ------------------------------------------------------------ new pull request

  Future<void> _newPull() async {
    List<String> branches;
    try {
      branches = await ref.read(githubReposProvider).branches(widget.repo);
    } catch (e) {
      _toast(describeGitHubError(e));
      return;
    }
    if (!mounted) return;
    final others = branches.where((x) => x != widget.repo.defaultBranch).toList();
    if (others.isEmpty) {
      _toast('There is no other branch yet. Create a branch (and commit something on it) first.');
      return;
    }
    var head = others.contains(widget.branch) ? widget.branch : others.first;
    var base = widget.repo.defaultBranch;
    var draft = false;
    final t = TextEditingController(text: head);
    final b = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('New pull request'),
          content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
            DropdownButtonFormField<String>(initialValue: head, decoration: const InputDecoration(labelText: 'Changes from branch'), items: [for (final x in branches) DropdownMenuItem(value: x, child: Text(x))], onChanged: (v) => setD(() => head = v ?? head)),
            DropdownButtonFormField<String>(initialValue: base, decoration: const InputDecoration(labelText: 'Into branch'), items: [for (final x in branches) DropdownMenuItem(value: x, child: Text(x))], onChanged: (v) => setD(() => base = v ?? base)),
            TextField(controller: t, decoration: const InputDecoration(labelText: 'Title')),
            TextField(controller: b, maxLines: 4, decoration: const InputDecoration(labelText: 'Description')),
            SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Draft'), value: draft, onChanged: (v) => setD(() => draft = v)),
          ])),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Next'))],
        ),
      ),
    );
    if (ok != true || t.text.trim().isEmpty || !mounted) return;
    if (head == base) {
      _toast('Choose two different branches.');
      return;
    }
    setState(() => _busy = true);
    try {
      final cmp = await _svc.compare(widget.repo, base, head);
      if (!mounted) return;
      setState(() => _busy = false);
      if (cmp.aheadBy == 0) {
        _toast('"$head" has nothing new compared with "$base".');
        return;
      }
      if (!await _confirm('Open this pull request?', 'Repository: ${widget.repo.fullName}\n$head -> $base\n${cmp.aheadBy} commit(s), ${cmp.files} file(s) changed${cmp.behindBy > 0 ? ', ${cmp.behindBy} behind $base' : ''}\nTitle: ${t.text.trim()}${draft ? '\n(draft)' : ''}', 'Open')) return;
      setState(() => _busy = true);
      final pr = await _svc.createPull(widget.repo, title: t.text.trim(), head: head, base: base, body: b.text, draft: draft);
      if (mounted) _open(pr.number, true);
    } catch (e) {
      _toast(describeGitHubError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _list<T>(List<T>? items, Widget Function(T) tile, String empty) {
    if (_error != null) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center)));
    if (items == null) return const Center(child: CircularProgressIndicator());
    if (items.isEmpty) return Center(child: Text(empty));
    return ListView(padding: const EdgeInsets.only(bottom: 90), children: [for (final i in items) tile(i)]);
  }

  @override
  Widget build(BuildContext context) {
    final onPulls = _tabs.index == 0;
    return Scaffold(
      appBar: AppBar(
        title: Text('PRs and issues - ${widget.repo.name}', maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          PopupMenuButton<String>(
            tooltip: 'Show',
            icon: const Icon(Icons.filter_list_rounded),
            onSelected: (v) {
              _state = v;
              _load();
            },
            itemBuilder: (_) => const [PopupMenuItem(value: 'open', child: Text('Open')), PopupMenuItem(value: 'closed', child: Text('Closed')), PopupMenuItem(value: 'all', child: Text('All'))],
          ),
          IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh_rounded), onPressed: _load),
        ],
        bottom: TabBar(controller: _tabs, tabs: [Tab(text: 'Pull requests${_pulls == null ? '' : ' (${_pulls!.length})'}'), Tab(text: 'Issues${_issues == null ? '' : ' (${_issues!.length})'}')]),
      ),
      floatingActionButton: FloatingActionButton.extended(onPressed: _busy ? null : (onPulls ? _newPull : _newIssue), icon: const Icon(Icons.add_rounded), label: Text(onPulls ? 'New pull request' : 'New issue')),
      body: SafeArea(
        child: Column(children: [
          if (_busy) const LinearProgressIndicator(minHeight: 3),
          Expanded(
            child: TabBarView(controller: _tabs, children: [
              _list<PullInfo>(
                _pulls,
                (p) => ListTile(
                  leading: Icon(p.merged ? Icons.merge_type_rounded : (p.open ? Icons.call_merge_rounded : Icons.cancel_outlined), color: p.merged ? Colors.purple : (p.open ? Colors.green : null)),
                  title: Text('#${p.number} ${p.title}', maxLines: 2, overflow: TextOverflow.ellipsis),
                  subtitle: Text('${p.headRef} -> ${p.baseRef} by ${p.user}${p.draft ? ' (draft)' : ''}'),
                  onTap: () => _open(p.number, true),
                ),
                'No pull requests here.',
              ),
              _list<IssueInfo>(
                _issues,
                (i) => ListTile(
                  leading: Icon(i.open ? Icons.error_outline_rounded : Icons.check_circle_outline_rounded, color: i.open ? Colors.green : Colors.purple),
                  title: Text('#${i.number} ${i.title}', maxLines: 2, overflow: TextOverflow.ellipsis),
                  subtitle: Text('${i.user}${i.labels.isEmpty ? '' : ' - ${i.labels.join(', ')}'} - ${i.comments} comments'),
                  onTap: () => _open(i.number, false),
                ),
                'No issues here.',
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}
