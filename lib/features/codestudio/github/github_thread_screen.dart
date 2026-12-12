import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import 'github_collab.dart';
import 'github_connection.dart';
import 'github_danger.dart';
import 'github_errors.dart';
import 'github_repos.dart';

final githubCollabProvider = Provider<GitHubCollab>((ref) => GitHubCollab(ref.read(githubApiProvider)));

/// One issue or pull request: text, comments, labels; for a pull request also checks, changed files (diff), reviews and merge.
/// Every change asks first; merging needs the typed repository name. No banner ad here.
class GitHubThreadScreen extends ConsumerStatefulWidget {
  const GitHubThreadScreen({super.key, required this.repo, required this.number, required this.isPull});

  final GitHubRepo repo;
  final int number;
  final bool isPull;

  @override
  ConsumerState<GitHubThreadScreen> createState() => _GitHubThreadScreenState();
}

class _GitHubThreadScreenState extends ConsumerState<GitHubThreadScreen> {
  IssueInfo? _issue;
  PullInfo? _pull;
  List<CommentInfo> _comments = const [];
  List<PullFile> _files = const [];
  List<ReviewInfo> _reviews = const [];
  ChecksSummary? _checks;
  String? _error;
  bool _busy = false;
  final _commentC = TextEditingController();

  GitHubCollab get _svc => ref.read(githubCollabProvider);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _commentC.dispose();
    super.dispose();
  }

  void _toast(String m) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  Future<void> _load() async {
    try {
      final issue = await _svc.issue(widget.repo, widget.number);
      final comments = await _svc.comments(widget.repo, widget.number);
      PullInfo? pull;
      var files = const <PullFile>[];
      var reviews = const <ReviewInfo>[];
      ChecksSummary? checks;
      if (widget.isPull) {
        pull = await _svc.pull(widget.repo, widget.number);
        files = await _svc.files(widget.repo, widget.number);
        reviews = await _svc.reviews(widget.repo, widget.number);
        try {
          checks = await _svc.checks(widget.repo, pull.headSha);
        } catch (_) {
          checks = null; // Checks permission missing or no checks: not an error for the page
        }
      }
      if (!mounted) return;
      setState(() {
        _issue = issue;
        _pull = pull;
        _comments = comments;
        _files = files;
        _reviews = reviews;
        _checks = checks;
        _error = null;
      });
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

  Future<void> _run(Future<void> Function() job, String done) async {
    setState(() => _busy = true);
    try {
      await job();
      _toast(done);
      await _load();
    } catch (e) {
      _toast(describeGitHubError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _sendComment() async {
    final text = _commentC.text.trim();
    if (text.isEmpty) return;
    await _run(() => _svc.addComment(widget.repo, widget.number, text), 'Comment added');
    _commentC.clear();
  }

  Future<void> _edit() async {
    final i = _issue!;
    final t = TextEditingController(text: i.title);
    final b = TextEditingController(text: i.body);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Edit'),
        content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: t, decoration: const InputDecoration(labelText: 'Title')),
          TextField(controller: b, maxLines: 6, decoration: const InputDecoration(labelText: 'Description')),
        ])),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save'))],
      ),
    );
    if (ok != true || t.text.trim().isEmpty) return;
    await _run(() => _svc.updateIssue(widget.repo, widget.number, title: t.text.trim(), body: b.text), 'Saved');
  }

  Future<void> _toggleState() async {
    final i = _issue!;
    final closing = i.open;
    final what = widget.isPull ? 'pull request' : 'issue';
    if (!await _confirm(closing ? 'Close this $what?' : 'Reopen this $what?', '#${i.number} ${i.title}', closing ? 'Close' : 'Reopen')) return;
    await _run(() => _svc.updateIssue(widget.repo, widget.number, state: closing ? 'closed' : 'open'), closing ? 'Closed' : 'Reopened');
  }

  Future<void> _review() async {
    final c = TextEditingController();
    var event = 'COMMENT';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('Review'),
          content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'COMMENT', label: Text('Comment')),
                ButtonSegment(value: 'APPROVE', label: Text('Approve')),
                ButtonSegment(value: 'REQUEST_CHANGES', label: Text('Changes')),
              ],
              selected: {event},
              onSelectionChanged: (v) => setD(() => event = v.first),
            ),
            const SizedBox(height: 8),
            TextField(controller: c, maxLines: 4, decoration: const InputDecoration(labelText: 'Message')),
            const Text('GitHub does not allow approving your own pull request.', style: TextStyle(fontSize: 11)),
          ])),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Submit'))],
        ),
      ),
    );
    if (ok != true) return;
    if (event != 'APPROVE' && c.text.trim().isEmpty) {
      _toast('Please write a message.');
      return;
    }
    await _run(() => _svc.submitReview(widget.repo, widget.number, event, c.text.trim()), 'Review sent');
  }

  Future<void> _requestReviewer() async {
    final c = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Request a review'),
        content: TextField(controller: c, autofocus: true, decoration: const InputDecoration(labelText: 'GitHub username')),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Request'))],
      ),
    );
    if (ok != true || c.text.trim().isEmpty) return;
    await _run(() => _svc.requestReviewers(widget.repo, widget.number, [c.text.trim()]), 'Review requested');
  }

  Future<void> _merge() async {
    final pr = _pull!;
    if (pr.draft) {
      _toast('This is a draft. Mark it ready on github.com first.');
      return;
    }
    if (pr.hasConflicts) {
      _toast('This pull request has merge conflicts. Fix them first (Fyleon does not resolve conflicts yet).');
      return;
    }
    var method = 'merge';
    final typed = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text('Merge #${pr.number}?'),
          content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${pr.headRef} into ${pr.baseRef}\n${pr.changedFiles} files, +${pr.additions} -${pr.deletions}\nChecks: ${_checks == null ? 'unknown' : _checks!.state.name}\nGitHub says: ${pr.mergeableState}'),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              initialValue: method,
              decoration: const InputDecoration(labelText: 'How'),
              items: const [
                DropdownMenuItem(value: 'merge', child: Text('Merge commit')),
                DropdownMenuItem(value: 'squash', child: Text('Squash and merge')),
                DropdownMenuItem(value: 'rebase', child: Text('Rebase and merge')),
              ],
              onChanged: (v) => setD(() => method = v ?? method),
            ),
            const SizedBox(height: 8),
            Text('Merging changes ${pr.baseRef}. To confirm, type: ${widget.repo.fullName}', style: const TextStyle(fontWeight: FontWeight.w700)),
            TextField(controller: typed, decoration: const InputDecoration(hintText: 'owner/repository')),
          ])),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Merge'))],
        ),
      ),
    );
    if (ok != true) return;
    await _run(() => _svc.merge(widget.repo, pr, method: method, confirm: DangerConfirmation(typed.text)), 'Merged');
  }

  Widget _diff(PullFile f) {
    final lines = parseUnifiedPatch(f.patch);
    final shown = lines.take(400).toList();
    final scheme = Theme.of(context).colorScheme;
    return ExpansionTile(
      dense: true,
      title: Text(f.filename, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
      subtitle: Text('${f.status}  +${f.additions} -${f.deletions}', style: const TextStyle(fontSize: 11)),
      children: [
        if (f.patch.isEmpty) const Padding(padding: EdgeInsets.all(12), child: Text('No text diff (binary or very large file).')),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final l in shown)
              Container(
                color: switch (l.kind) {
                  PatchKind.add => Colors.green.withValues(alpha: 0.2),
                  PatchKind.remove => scheme.error.withValues(alpha: 0.2),
                  PatchKind.hunk => scheme.primaryContainer,
                  _ => null,
                },
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text('${switch (l.kind) { PatchKind.add => '+', PatchKind.remove => '-', _ => ' ' }} ${l.text}', style: const TextStyle(fontFamily: 'monospace', fontSize: 11)),
              ),
            if (lines.length > shown.length) Padding(padding: const EdgeInsets.all(8), child: Text('... ${lines.length - shown.length} more lines (open on github.com)')),
          ]),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final i = _issue;
    final pr = _pull;
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text('${widget.isPull ? 'PR' : 'Issue'} #${widget.number}'),
        actions: [
          IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh_rounded), onPressed: _load),
          if (i != null) IconButton(tooltip: 'Open on github.com', icon: const Icon(Icons.open_in_new_rounded), onPressed: () => launchUrl(Uri.parse(i.url), mode: LaunchMode.externalApplication)),
        ],
      ),
      body: SafeArea(
        child: _error != null
            ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center)))
            : i == null
                ? const Center(child: CircularProgressIndicator())
                : Column(children: [
                    if (_busy) const LinearProgressIndicator(minHeight: 3),
                    Expanded(
                      child: ListView(padding: const EdgeInsets.all(16), children: [
                        Text(i.title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
                        const SizedBox(height: 4),
                        Wrap(spacing: 6, children: [
                          Chip(label: Text(pr != null && pr.merged ? 'merged' : i.state), backgroundColor: i.open ? Colors.green.withValues(alpha: 0.25) : scheme.surfaceContainerHighest),
                          if (pr != null && pr.draft) const Chip(label: Text('draft')),
                          for (final l in i.labels) Chip(label: Text(l)),
                        ]),
                        Text('by ${i.user} on ${i.createdAt.split('T').first}', style: TextStyle(color: scheme.onSurfaceVariant)),
                        const SizedBox(height: 8),
                        SelectableText(i.body.isEmpty ? '(no description)' : i.body),
                        const SizedBox(height: 8),
                        Wrap(spacing: 8, runSpacing: 8, children: [
                          OutlinedButton.icon(onPressed: _busy ? null : _edit, icon: const Icon(Icons.edit_rounded), label: const Text('Edit')),
                          if (pr == null || !pr.merged) OutlinedButton.icon(onPressed: _busy ? null : _toggleState, icon: Icon(i.open ? Icons.cancel_outlined : Icons.restart_alt_rounded), label: Text(i.open ? 'Close' : 'Reopen')),
                          if (pr != null && pr.open) ...[
                            OutlinedButton.icon(onPressed: _busy ? null : _review, icon: const Icon(Icons.rate_review_outlined), label: const Text('Review')),
                            OutlinedButton.icon(onPressed: _busy ? null : _requestReviewer, icon: const Icon(Icons.person_add_alt_1_rounded), label: const Text('Request review')),
                            FilledButton.icon(onPressed: _busy ? null : _merge, icon: const Icon(Icons.merge_rounded), label: const Text('Merge')),
                          ],
                        ]),
                        if (pr != null) ...[
                          const SizedBox(height: 12),
                          Card(
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text('${pr.headRef} -> ${pr.baseRef}', style: const TextStyle(fontWeight: FontWeight.w800)),
                                Text('${pr.changedFiles} files, +${pr.additions} -${pr.deletions}'),
                                Text(pr.hasConflicts ? 'Merge conflicts: yes (fix on github.com or locally)' : 'Merge conflicts: ${pr.mergeable == null ? 'GitHub is still checking' : 'none'}'),
                                if (_checks != null) ...[
                                  Text('Checks: ${_checks!.state.name}', style: const TextStyle(fontWeight: FontWeight.w700)),
                                  for (final l in _checks!.lines.take(8)) Text('  $l', style: const TextStyle(fontSize: 12)),
                                ],
                              ]),
                            ),
                          ),
                          if (_reviews.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            const Text('Reviews', style: TextStyle(fontWeight: FontWeight.w800)),
                            for (final r in _reviews) ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: Icon(r.state == 'APPROVED' ? Icons.check_circle_rounded : (r.state == 'CHANGES_REQUESTED' ? Icons.error_rounded : Icons.comment_rounded)), title: Text('${r.user}: ${r.state.toLowerCase().replaceAll('_', ' ')}'), subtitle: r.body.isEmpty ? null : Text(r.body)),
                          ],
                          const SizedBox(height: 8),
                          const Text('Changed files', style: TextStyle(fontWeight: FontWeight.w800)),
                          for (final f in _files) _diff(f),
                        ],
                        const SizedBox(height: 12),
                        Text('Comments (${_comments.length})', style: const TextStyle(fontWeight: FontWeight.w800)),
                        for (final c in _comments)
                          Card(child: Padding(padding: const EdgeInsets.all(10), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('${c.user}  ${c.createdAt.split('T').first}', style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)), SelectableText(c.body)]))),
                      ]),
                    ),
                    Padding(
                      padding: EdgeInsets.fromLTRB(12, 4, 12, 8 + MediaQuery.of(context).viewInsets.bottom),
                      child: Row(children: [
                        Expanded(child: TextField(controller: _commentC, minLines: 1, maxLines: 4, decoration: const InputDecoration(hintText: 'Write a comment'))),
                        IconButton(tooltip: 'Send', icon: const Icon(Icons.send_rounded), onPressed: _busy ? null : _sendComment),
                      ]),
                    ),
                  ]),
      ),
    );
  }
}
