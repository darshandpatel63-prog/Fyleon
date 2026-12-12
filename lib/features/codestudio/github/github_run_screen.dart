import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:url_launcher/url_launcher.dart';

import '../../../shared/widgets/animations.dart';
import '../folder_picker_screen.dart';
import '../zipws/zip_workspace_screen.dart';
import 'github_actions.dart';
import 'github_connection.dart';
import 'github_errors.dart';
import 'github_repos.dart';

final githubActionsProvider = Provider<GitHubActionsService>((ref) => GitHubActionsService(ref.read(githubApiProvider)));

IconData runIcon(String status, String? conclusion) {
  if (status != 'completed') return status == 'queued' ? Icons.schedule_rounded : Icons.autorenew_rounded;
  switch (conclusion) {
    case 'success':
      return Icons.check_circle_rounded;
    case 'failure':
    case 'timed_out':
      return Icons.cancel_rounded;
    case 'cancelled':
      return Icons.block_rounded;
    default:
      return Icons.remove_circle_outline_rounded;
  }
}

Color runColor(BuildContext c, String status, String? conclusion) {
  if (status != 'completed') return Colors.orange;
  switch (conclusion) {
    case 'success':
      return Colors.green;
    case 'failure':
    case 'timed_out':
      return Theme.of(c).colorScheme.error;
    default:
      return Theme.of(c).colorScheme.outline;
  }
}

/// One workflow run: jobs and steps, logs, cancel / re-run, artifacts. Refreshes by itself ONLY while the run is queued or running
/// and this screen is open. No banner ad here.
class GitHubRunScreen extends ConsumerStatefulWidget {
  const GitHubRunScreen({super.key, required this.repo, required this.runId, required this.title});

  final GitHubRepo repo;
  final int runId;
  final String title;

  @override
  ConsumerState<GitHubRunScreen> createState() => _GitHubRunScreenState();
}

class _GitHubRunScreenState extends ConsumerState<GitHubRunScreen> {
  WorkflowRun? _run;
  List<JobInfo> _jobs = const [];
  List<ArtifactInfo> _artifacts = const [];
  String? _error;
  String? _explain;
  bool _busy = false;
  Timer? _timer;

  GitHubActionsService get _svc => ref.read(githubActionsProvider);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _toast(String m) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  Future<void> _load() async {
    try {
      final run = await _svc.run(widget.repo, widget.runId);
      final jobs = await _svc.jobs(widget.repo, widget.runId);
      final arts = run.running ? const <ArtifactInfo>[] : await _svc.artifacts(widget.repo, widget.runId);
      if (!mounted) return;
      setState(() {
        _run = run;
        _jobs = jobs;
        _artifacts = arts;
        _error = null;
      });
      _timer?.cancel();
      if (run.running) _timer = Timer(const Duration(seconds: 8), _load); // only while it runs
    } catch (e) {
      if (mounted) setState(() => _error = describeGitHubError(e));
    }
  }

  Future<bool> _confirm(String title, String body, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(title: Text(title), content: Text(body), actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(action)),
        ]),
      ) ??
      false;

  Future<void> _do(Future<void> Function() action, String done) async {
    setState(() => _busy = true);
    try {
      await action();
      _toast(done);
      await Future<void>.delayed(const Duration(seconds: 2));
      await _load();
    } catch (e) {
      _toast(describeGitHubError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _showLog(JobInfo job) async {
    setState(() => _busy = true);
    String? text;
    try {
      text = await _svc.jobLog(widget.repo, job.id);
    } catch (e) {
      _toast(describeGitHubError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (text == null || !mounted) return;
    final errors = extractLogErrors(text);
    final log = text;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(ctx).height * 0.8,
          child: Column(children: [
            ListTile(
              title: Text('Log: ${job.name}', style: const TextStyle(fontWeight: FontWeight.w800)),
              trailing: IconButton(tooltip: 'Copy all', icon: const Icon(Icons.copy_rounded), onPressed: () => Clipboard.setData(ClipboardData(text: log))),
            ),
            if (errors.isNotEmpty)
              Container(
                width: double.infinity,
                color: Theme.of(ctx).colorScheme.errorContainer,
                padding: const EdgeInsets.all(12),
                child: Text('Problems found in this log:\n${errors.map((e) => '- $e').join('\n')}', style: const TextStyle(fontSize: 12)),
              ),
            Expanded(child: SingleChildScrollView(padding: const EdgeInsets.all(12), child: SelectableText(log, style: const TextStyle(fontFamily: 'monospace', fontSize: 11)))),
          ]),
        ),
      ),
    );
  }

  Future<void> _explainFailure() async {
    final base = describeFailure(_jobs);
    setState(() => _explain = base.isEmpty ? 'No failed job found.' : base);
    final failed = _jobs.where((j) => j.conclusion == 'failure' || j.conclusion == 'timed_out').firstOrNull;
    if (failed == null) return;
    try {
      final errors = extractLogErrors(await _svc.jobLog(widget.repo, failed.id));
      if (mounted && errors.isNotEmpty) setState(() => _explain = '$base\n\nFrom the log:\n${errors.map((e) => '- $e').join('\n')}');
    } catch (_) {}
  }

  Future<void> _downloadArtifact(ArtifactInfo a) async {
    final dir = await Navigator.of(context).push<String>(fadeSlideRoute(const FolderPickerScreen(title: 'Save the artifact into this folder')));
    if (dir == null || !mounted) return;
    var out = p.join(dir, '${a.name}.zip');
    var i = 2;
    while (File(out).existsSync()) {
      out = p.join(dir, '${a.name} ($i).zip');
      i++;
    }
    final ok = await _confirm('Download artifact?', '${a.name} (${(a.size / 1024).round()} KB) will be saved as\n$out', 'Download');
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    try {
      final bytes = await _svc.downloadArtifact(widget.repo, a.id);
      await File(out).writeAsBytes(bytes);
      _toast('Saved ${p.basename(out)}');
      if (!mounted) return;
      final open = await _confirm('Saved', 'Open it as a ZIP workspace now?', 'Open');
      if (open && mounted) await Navigator.of(context).push(fadeSlideRoute(ZipWorkspaceScreen(path: out)));
    } catch (e) {
      _toast(describeGitHubError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final run = _run;
    return Scaffold(
      appBar: AppBar(title: Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis), actions: [
        IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh_rounded), onPressed: _load),
        if (run != null) IconButton(tooltip: 'Open on github.com', icon: const Icon(Icons.open_in_new_rounded), onPressed: () => launchUrl(Uri.parse(run.url), mode: LaunchMode.externalApplication)),
      ]),
      body: SafeArea(
        child: _error != null
            ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center)))
            : run == null
                ? const Center(child: CircularProgressIndicator())
                : ListView(padding: const EdgeInsets.all(16), children: [
                    if (_busy) const LinearProgressIndicator(minHeight: 3),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(runIcon(run.status, run.conclusion), color: runColor(context, run.status, run.conclusion), size: 32),
                      title: Text('#${run.number}  ${run.running ? run.status.replaceAll('_', ' ') : (run.conclusion ?? 'done')}', style: const TextStyle(fontWeight: FontWeight.w800)),
                      subtitle: Text('${run.event} on ${run.branch}, attempt ${run.attempt}${run.running ? '\nUpdating by itself while it runs' : ''}'),
                    ),
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      if (run.running)
                        OutlinedButton.icon(
                          onPressed: _busy ? null : () async {
                            if (await _confirm('Cancel this run?', 'The run on branch ${run.branch} will be stopped.', 'Cancel run')) await _do(() => _svc.cancel(widget.repo, run.id), 'Cancel requested');
                          },
                          icon: const Icon(Icons.stop_circle_outlined),
                          label: const Text('Cancel run'),
                        ),
                      if (!run.running)
                        OutlinedButton.icon(
                          onPressed: _busy ? null : () async {
                            if (await _confirm('Run again?', 'All jobs of this run will start again.', 'Run again')) await _do(() => _svc.rerun(widget.repo, run.id), 'Started again');
                          },
                          icon: const Icon(Icons.replay_rounded),
                          label: const Text('Re-run all'),
                        ),
                      if (!run.running && !run.succeeded)
                        OutlinedButton.icon(
                          onPressed: _busy ? null : () async {
                            if (await _confirm('Re-run failed jobs?', 'Only the failed jobs will start again.', 'Re-run')) await _do(() => _svc.rerun(widget.repo, run.id, failedOnly: true), 'Started again');
                          },
                          icon: const Icon(Icons.replay_circle_filled_outlined),
                          label: const Text('Re-run failed'),
                        ),
                      if (!run.running && !run.succeeded) FilledButton.tonalIcon(onPressed: _busy ? null : _explainFailure, icon: const Icon(Icons.help_outline_rounded), label: const Text('Explain the failure')),
                    ]),
                    if (_explain != null) Card(color: Theme.of(context).colorScheme.errorContainer, child: Padding(padding: const EdgeInsets.all(12), child: Text(_explain!))),
                    const SizedBox(height: 12),
                    const Text('Jobs', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                    for (final j in _jobs)
                      ExpansionTile(
                        initiallyExpanded: j.conclusion == 'failure',
                        leading: Icon(runIcon(j.status, j.conclusion), color: runColor(context, j.status, j.conclusion)),
                        title: Text(j.name),
                        subtitle: Text(j.status == 'completed' ? (j.conclusion ?? 'done') : j.status.replaceAll('_', ' ')),
                        children: [
                          for (final s in j.steps) ListTile(dense: true, leading: Icon(runIcon(s.status, s.conclusion), size: 18, color: runColor(context, s.status, s.conclusion)), title: Text('${s.number}. ${s.name}')),
                          TextButton.icon(onPressed: _busy ? null : () => _showLog(j), icon: const Icon(Icons.article_outlined), label: const Text('Read the log')),
                        ],
                      ),
                    if (_artifacts.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      const Text('Artifacts (results)', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                      for (final a in _artifacts)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.inventory_2_outlined),
                          title: Text(a.name),
                          subtitle: Text(a.expired ? 'Expired on GitHub' : '${(a.size / 1024).round()} KB'),
                          trailing: a.expired ? null : IconButton(icon: const Icon(Icons.download_rounded), onPressed: _busy ? null : () => _downloadArtifact(a)),
                        ),
                    ],
                  ]),
      ),
    );
  }
}
