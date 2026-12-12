import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../shared/widgets/animations.dart';
import '../../editor/editor_screen.dart';
import 'github_actions.dart';
import 'github_connection.dart';
import 'github_errors.dart';
import 'github_repos.dart';
import 'github_run_screen.dart';

/// GitHub Actions of one repository: workflows (run, edit file, enable / disable) and run history.
/// Native GitHub workflows only. Fyleon Forge (local) is a separate feature. No banner ad here.
class GitHubActionsScreen extends ConsumerStatefulWidget {
  const GitHubActionsScreen({super.key, required this.repo, required this.branch});

  final GitHubRepo repo;
  final String branch;

  @override
  ConsumerState<GitHubActionsScreen> createState() => _GitHubActionsScreenState();
}

class _GitHubActionsScreenState extends ConsumerState<GitHubActionsScreen> {
  List<WorkflowInfo>? _workflows;
  List<WorkflowRun>? _runs;
  String? _error;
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
    _timer?.cancel();
    try {
      final w = await _svc.workflows(widget.repo);
      final r = await _svc.runs(widget.repo);
      if (!mounted) return;
      setState(() {
        _workflows = w;
        _runs = r;
        _error = null;
      });
      if (r.any((x) => x.running)) _timer = Timer(const Duration(seconds: 15), _load); // only while something runs and this screen is open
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

  void _openRun(WorkflowRun r) => Navigator.of(context).push(fadeSlideRoute(GitHubRunScreen(repo: widget.repo, runId: r.id, title: '${r.name} #${r.number}'))).then((_) => _load());

  // ------------------------------------------------------------ run a workflow with its inputs

  Future<void> _runWorkflow(WorkflowInfo w) async {
    setState(() => _busy = true);
    String yaml;
    try {
      final f = await ref.read(githubReposProvider).readFile(widget.repo, w.path, widget.branch);
      yaml = String.fromCharCodes(f.bytes);
    } catch (e) {
      _toast(describeGitHubError(e));
      return;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!hasWorkflowDispatch(yaml)) {
      _toast('This workflow has no manual trigger (workflow_dispatch), so it cannot be started by hand.');
      return;
    }
    final inputs = parseDispatchInputs(yaml);
    final values = {for (final i in inputs) i.name: i.defaultValue};
    final refC = TextEditingController(text: widget.branch);
    if (!mounted) return;
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text('Run ${w.name}'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              TextField(controller: refC, decoration: const InputDecoration(labelText: 'Branch or tag to run on')),
              for (final i in inputs) ...[
                const SizedBox(height: 12),
                if (i.type == 'boolean')
                  SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(i.name), subtitle: i.description.isEmpty ? null : Text(i.description, style: const TextStyle(fontSize: 11)), value: values[i.name] == 'true', onChanged: (v) => setD(() => values[i.name] = '$v'))
                else if (i.type == 'choice' && i.options.isNotEmpty)
                  DropdownButtonFormField<String>(
                    initialValue: i.options.contains(values[i.name]) ? values[i.name] : i.options.first,
                    decoration: InputDecoration(labelText: i.name, helperText: i.description.isEmpty ? null : i.description, helperMaxLines: 4),
                    items: [for (final o in i.options) DropdownMenuItem(value: o, child: Text(o))],
                    onChanged: (v) => setD(() => values[i.name] = v ?? ''),
                  )
                else
                  TextFormField(
                    initialValue: values[i.name],
                    decoration: InputDecoration(labelText: i.name, helperText: i.description.isEmpty ? null : i.description, helperMaxLines: 4),
                    keyboardType: i.type == 'number' ? TextInputType.number : TextInputType.text,
                    onChanged: (v) => values[i.name] = v,
                  ),
              ],
              const SizedBox(height: 12),
              const Text('This starts a real run on GitHub (it uses your GitHub Actions minutes).', style: TextStyle(fontSize: 12)),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Run')),
          ],
        ),
      ),
    );
    if (go != true || !mounted) return;
    setState(() => _busy = true);
    try {
      final run = await _svc.dispatch(widget.repo, w.id, refC.text.trim().isEmpty ? widget.branch : refC.text.trim(), values);
      if (!mounted) return;
      if (run != null) {
        _openRun(run);
      } else {
        _toast('Started. It can take a few seconds to appear in the list; tap refresh.');
        await _load();
      }
    } catch (e) {
      _toast(describeGitHubError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ------------------------------------------------------------ edit the workflow file (needs the Workflows permission)

  Future<void> _editFile(WorkflowInfo w) async {
    if (!widget.repo.canPush) {
      _toast('You do not have write access to this repository.');
      return;
    }
    setState(() => _busy = true);
    try {
      final f = await ref.read(githubReposProvider).readFile(widget.repo, w.path, widget.branch);
      final dir = await getTemporaryDirectory();
      final tmp = File(p.join(dir.path, 'ghwf', '${widget.repo.id}', p.posix.basename(w.path)));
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
      final ok = await _confirm('Commit the workflow change?', 'File: ${w.path}\nBranch: ${widget.branch}\n\nA changed workflow runs with the permissions of the repository. Only commit what you understand.', 'Commit');
      if (!ok || !mounted) return;
      setState(() => _busy = true);
      await ref.read(githubReposProvider).writeFile(widget.repo, w.path, after, branch: widget.branch, message: 'Update ${p.posix.basename(w.path)}', sha: f.sha);
      _toast('Committed.');
      await _load();
    } catch (e) {
      _toast(describeGitHubError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggle(WorkflowInfo w) async {
    final enable = !w.active;
    final ok = await _confirm(enable ? 'Enable workflow?' : 'Disable workflow?', enable ? '${w.name} can run again.' : '${w.name} will not run until you enable it again.', enable ? 'Enable' : 'Disable');
    if (!ok) return;
    try {
      await _svc.setEnabled(widget.repo, w.id, enable);
      await _load();
    } catch (e) {
      _toast(describeGitHubError(e));
    }
  }

  void _workflowMenu(WorkflowInfo w) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(title: Text(w.name, style: const TextStyle(fontWeight: FontWeight.w800)), subtitle: Text(w.path)),
          if (w.active) ListTile(leading: const Icon(Icons.play_arrow_rounded), title: const Text('Run now'), onTap: () { Navigator.pop(ctx); _runWorkflow(w); }),
          ListTile(leading: const Icon(Icons.edit_note_rounded), title: const Text('View / edit the file'), onTap: () { Navigator.pop(ctx); _editFile(w); }),
          ListTile(leading: Icon(w.active ? Icons.pause_circle_outline_rounded : Icons.play_circle_outline_rounded), title: Text(w.active ? 'Disable' : 'Enable'), onTap: () { Navigator.pop(ctx); _toggle(w); }),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ws = _workflows;
    final rs = _runs;
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: Text('Actions - ${widget.repo.name}', maxLines: 1, overflow: TextOverflow.ellipsis),
          actions: [IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh_rounded), onPressed: _load)],
          bottom: const TabBar(tabs: [Tab(text: 'Workflows'), Tab(text: 'Runs')]),
        ),
        body: SafeArea(
          child: _error != null
              ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center)))
              : ws == null || rs == null
                  ? const Center(child: CircularProgressIndicator())
                  : Column(children: [
                      if (_busy) const LinearProgressIndicator(minHeight: 3),
                      Expanded(
                        child: TabBarView(children: [
                          ws.isEmpty
                              ? const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('No workflows in this repository (.github/workflows/).', textAlign: TextAlign.center)))
                              : ListView(children: [
                                  for (final w in ws)
                                    ListTile(
                                      leading: Icon(w.active ? Icons.settings_suggest_rounded : Icons.pause_circle_outline_rounded),
                                      title: Text(w.name),
                                      subtitle: Text('${w.path}${w.active ? '' : '\nDisabled'}'),
                                      isThreeLine: !w.active,
                                      onTap: _busy ? null : () => _workflowMenu(w),
                                    ),
                                ]),
                          rs.isEmpty
                              ? const Center(child: Text('No runs yet.'))
                              : ListView(children: [
                                  for (final r in rs)
                                    ListTile(
                                      leading: Icon(runIcon(r.status, r.conclusion), color: runColor(context, r.status, r.conclusion)),
                                      title: Text('${r.name} #${r.number}'),
                                      subtitle: Text('${r.event} on ${r.branch} - ${r.createdAt.split('T').first}'),
                                      onTap: () => _openRun(r),
                                    ),
                                ]),
                        ]),
                      ),
                    ]),
        ),
      ),
    );
  }
}
