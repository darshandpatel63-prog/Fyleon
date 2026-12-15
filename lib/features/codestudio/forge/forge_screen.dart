import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../../shared/widgets/animations.dart';
import '../../editor/editor_screen.dart';
import '../github/github_connection.dart';
import 'forge_actions.dart';
import 'forge_model.dart';
import 'forge_parser.dart';
import 'forge_runner.dart';
import 'forge_templates.dart';

/// Fyleon Forge for one project: workflows in `.fyleon/forge/workflows/`, run locally, logs. Nothing runs by itself and nothing
/// leaves the phone: Forge steps cannot use the network or GitHub in this version. No banner ad here.
class ForgeScreen extends ConsumerStatefulWidget {
  const ForgeScreen({super.key, required this.root});

  final String root;

  @override
  ConsumerState<ForgeScreen> createState() => _ForgeScreenState();
}

class _ForgeScreenState extends ConsumerState<ForgeScreen> {
  final _registry = defaultForgeRegistry();
  List<File> _files = const [];
  final _results = <String, ForgeParseResult>{};

  @override
  void initState() {
    super.initState();
    _scan();
  }

  void _scan() {
    final files = listForgeWorkflows(widget.root);
    _results.clear();
    for (final f in files) {
      try {
        _results[f.path] = parseForge(f.readAsStringSync(), knownActions: _registry.ids);
      } catch (_) {
        _results[f.path] = const ForgeParseResult(null, [ForgeIssue('The file could not be read.')]);
      }
    }
    setState(() => _files = files);
  }

  void _toast(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _newFromTemplate() async {
    final t = await showModalBottomSheet<ForgeTemplate>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          const ListTile(title: Text('New workflow from a template', style: TextStyle(fontWeight: FontWeight.w800))),
          for (final t in forgeTemplates) ListTile(leading: const Icon(Icons.description_outlined), title: Text(t.title), subtitle: Text(t.description), onTap: () => Navigator.pop(ctx, t)),
        ]),
      ),
    );
    if (t == null || !mounted) return;
    final path = await saveForgeTemplate(widget.root, t);
    _toast('Saved ${p.basename(path)}');
    _scan();
  }

  void _showIssues(File f, ForgeParseResult r) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.7),
          child: ListView(shrinkWrap: true, children: [
            ListTile(title: Text(p.basename(f.path), style: const TextStyle(fontWeight: FontWeight.w800)), subtitle: Text(r.issues.isEmpty ? 'No problems.' : '${r.errors} errors, ${r.warnings} warnings')),
            for (final i in r.issues) ListTile(dense: true, leading: Icon(i.error ? Icons.error_outline_rounded : Icons.warning_amber_rounded, color: i.error ? Theme.of(ctx).colorScheme.error : Colors.orange), title: Text(i.message), subtitle: i.where.isEmpty && i.line == null ? null : Text('${i.where}${i.line == null ? '' : ' (line ${i.line})'}')),
          ]),
        ),
      ),
    );
  }

  Future<void> _run(File f, ForgeWorkflow wf) async {
    final values = {for (final i in wf.inputs) i.name: i.defaultValue};
    final shellSteps = wf.allSteps.where((s) => s.run != null).toList();
    final githubSteps = [
      for (final j in wf.jobs.values)
        for (final s in j.steps)
          if (s.uses != null && _registry.find(s.uses!)?.githubLevel != null) (job: j.id, step: s, level: _registry.find(s.uses!)!.githubLevel!),
    ];
    final connected = ref.read(githubConnectionProvider).connected;
    final writesGitHub = githubSteps.any((g) => g.level == 'write');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text('Run ${wf.name}'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('It may ${wf.permissions.canWrite ? 'READ and WRITE files in this project' : 'only read files in this project'}. Network: ${wf.permissions.network == 'allow' ? 'allowed (not used by this version)' : 'off'}. Secret files (.env, keys) are never packed.', style: const TextStyle(fontSize: 12)),
              if (githubSteps.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text('Steps that run on GITHUB (${connected ? 'connected' : 'NOT connected: these steps will fail, local steps still run'}):', style: const TextStyle(fontWeight: FontWeight.w700)),
                for (final g in githubSteps) Text('  ${g.level == 'write' ? 'CHANGES' : 'reads'}: ${g.step.name} (${g.step.uses})${g.step.withArgs['repo'] == null ? '' : ' - ${g.step.withArgs['repo']}'}', style: const TextStyle(fontSize: 12)),
                if (writesGitHub) const Text('Pressing Run allows these steps to change things on GitHub. Nothing else on GitHub is touched, and nothing is uploaded that is not listed in the log.', style: TextStyle(fontSize: 12)),
              ],
              if (shellSteps.isNotEmpty) ...[
                const SizedBox(height: 8),
                const Text('Shell commands that will run on this computer:', style: TextStyle(fontWeight: FontWeight.w700)),
                for (final s in shellSteps) Text('  ${s.run}', style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
                if (Platform.isAndroid || Platform.isIOS) const Text('Shell commands do not work on this device; those steps will fail.', style: TextStyle(color: Colors.orange)),
              ],
              for (final i in wf.inputs) ...[
                const SizedBox(height: 12),
                if (i.type == 'boolean')
                  SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(i.name), subtitle: i.description.isEmpty ? null : Text(i.description), value: values[i.name] == 'true', onChanged: (v) => setD(() => values[i.name] = '$v'))
                else if (i.type == 'choice' && i.options.isNotEmpty)
                  DropdownButtonFormField<String>(
                    initialValue: i.options.contains(values[i.name]) ? values[i.name] : i.options.first,
                    decoration: InputDecoration(labelText: i.name, helperText: i.description.isEmpty ? null : i.description),
                    items: [for (final o in i.options) DropdownMenuItem(value: o, child: Text(o))],
                    onChanged: (v) => setD(() => values[i.name] = v ?? ''),
                  )
                else
                  TextFormField(initialValue: values[i.name], decoration: InputDecoration(labelText: '${i.name}${i.required ? ' *' : ''}', helperText: i.description.isEmpty ? null : i.description), keyboardType: i.type == 'number' ? TextInputType.number : TextInputType.text, onChanged: (v) => values[i.name] = v),
              ],
            ]),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Run'))],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    await Navigator.of(context).push(fadeSlideRoute(ForgeRunScreen(workflow: wf, root: widget.root, inputs: values, github: githubSteps.isEmpty ? null : ref.read(forgeGitHubProvider), githubWritesConfirmed: writesGitHub)));
    _scan();
  }

  void _logs() {
    final dir = Directory(p.join(widget.root, forgeLogDir));
    final logs = dir.existsSync() ? (dir.listSync().whereType<File>().where((f) => f.path.endsWith('.log')).toList()..sort((a, b) => b.path.compareTo(a.path))) : <File>[];
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: logs.isEmpty
            ? const Padding(padding: EdgeInsets.all(24), child: Text('No runs yet.'))
            : ListView(shrinkWrap: true, children: [
                for (final f in logs.take(20))
                  ListTile(
                    leading: const Icon(Icons.history_rounded),
                    title: Text(p.basename(f.path)),
                    onTap: () {
                      Navigator.pop(ctx);
                      Navigator.of(context).push(fadeSlideRoute(EditorScreen(path: f.path)));
                    },
                  ),
              ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Fyleon Forge'), actions: [IconButton(tooltip: 'Run history', icon: const Icon(Icons.history_rounded), onPressed: _logs), IconButton(tooltip: 'Check again', icon: const Icon(Icons.refresh_rounded), onPressed: _scan)]),
      floatingActionButton: FloatingActionButton.extended(onPressed: _newFromTemplate, icon: const Icon(Icons.add_rounded), label: const Text('New workflow')),
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.fromLTRB(0, 8, 0, 90), children: [
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Text('Forge runs on this device, inside this project only. Files: .fyleon/forge/workflows/*.forge.yml. This is NOT GitHub Actions (those are under the repository menu).', style: TextStyle(fontSize: 12)),
          ),
          if (_files.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Text('No Forge workflows in this project yet. Tap "New workflow" to start from a template.')),
          for (final f in _files)
            Builder(builder: (ctx) {
              final r = _results[f.path]!;
              final scheme = Theme.of(ctx).colorScheme;
              return ListTile(
                leading: Icon(r.valid ? Icons.check_circle_rounded : Icons.error_rounded, color: r.valid ? Colors.green : scheme.error),
                title: Text(r.workflow?.name ?? p.basename(f.path)),
                subtitle: Text('${p.basename(f.path)}\n${r.valid ? (r.warnings == 0 ? 'Valid' : 'Valid, ${r.warnings} warning(s)') : '${r.errors} error(s): tap to see'}'),
                isThreeLine: true,
                onTap: () => r.valid && r.warnings == 0 ? _run(f, r.workflow!) : _showIssues(f, r),
                trailing: PopupMenuButton<String>(
                  onSelected: (v) async {
                    if (v == 'run' && r.valid) {
                      _run(f, r.workflow!);
                    } else if (v == 'issues') {
                      _showIssues(f, r);
                    } else if (v == 'edit') {
                      await Navigator.of(context).push(fadeSlideRoute(EditorScreen(path: f.path)));
                      _scan();
                    }
                  },
                  itemBuilder: (_) => [
                    if (r.valid) const PopupMenuItem(value: 'run', child: Text('Run')),
                    const PopupMenuItem(value: 'issues', child: Text('Check result')),
                    const PopupMenuItem(value: 'edit', child: Text('Edit the file')),
                  ],
                ),
              );
            }),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: Text('Ready-made steps (Fyleon Actions)', style: TextStyle(fontWeight: FontWeight.w800)),
          ),
          for (final a in _registry.all) ExpansionTile(dense: true, title: Text(a.id), subtitle: Text(a.summary), children: [for (final h in a.inputsHelp) ListTile(dense: true, title: Text(h, style: const TextStyle(fontSize: 12)))]),
        ]),
      ),
    );
  }
}

/// Live view of one run. Cancel stops it before the next step.
class ForgeRunScreen extends StatefulWidget {
  const ForgeRunScreen({super.key, required this.workflow, required this.root, required this.inputs, this.github, this.githubWritesConfirmed = false});

  final ForgeGitHub? github;
  final bool githubWritesConfirmed;
  final ForgeWorkflow workflow;
  final String root;
  final Map<String, String> inputs;

  @override
  State<ForgeRunScreen> createState() => _ForgeRunScreenState();
}

class _ForgeRunScreenState extends State<ForgeRunScreen> {
  final _lines = <String>[];
  final _scroll = ScrollController();
  RunReport? _report;
  bool _cancel = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void dispose() {
    _cancel = true; // leaving the screen stops the run before its next step
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    final r = await ForgeRunner().run(widget.workflow, workspace: widget.root, inputs: widget.inputs, github: widget.github, githubWritesConfirmed: widget.githubWritesConfirmed, cancelled: () => _cancel, onLine: (l) {
      if (!mounted) return;
      setState(() => _lines.add(l));
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
      });
    });
    if (mounted) setState(() => _report = r);
  }

  @override
  Widget build(BuildContext context) {
    final r = _report;
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(widget.workflow.name), actions: [if (r == null) TextButton(onPressed: () => setState(() => _cancel = true), child: const Text('Cancel'))]),
      body: SafeArea(
        child: Column(children: [
          if (r == null) const LinearProgressIndicator(minHeight: 3),
          if (r != null)
            Container(
              width: double.infinity,
              color: r.success ? Colors.green.withValues(alpha: 0.2) : scheme.errorContainer,
              padding: const EdgeInsets.all(12),
              child: Text(r.error != null ? 'Could not start: ${r.error}' : (r.success ? 'Finished: success' : (r.cancelled ? 'Stopped' : 'Finished: FAILED (${r.failedJobs.join(', ')})')), style: const TextStyle(fontWeight: FontWeight.w800)),
            ),
          if (r != null && r.steps.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: Wrap(spacing: 6, runSpacing: 4, children: [
                for (final s in r.steps.where((s) => s.name != '(job)'))
                  Chip(
                    visualDensity: VisualDensity.compact,
                    avatar: Icon(s.status == StepStatus.success ? Icons.check_circle_rounded : (s.status == StepStatus.failed ? Icons.cancel_rounded : Icons.remove_circle_outline_rounded), size: 16, color: s.status == StepStatus.success ? Colors.green : (s.status == StepStatus.failed ? scheme.error : null)),
                    label: Text('${s.remote ? 'GITHUB: ' : 'local: '}${s.name}', style: const TextStyle(fontSize: 11)),
                  ),
              ]),
            ),
          Expanded(child: ListView.builder(controller: _scroll, padding: const EdgeInsets.all(12), itemCount: _lines.length, itemBuilder: (_, i) => SelectableText(_lines[i], style: const TextStyle(fontFamily: 'monospace', fontSize: 11)))),
          if (r?.logPath != null) Padding(padding: const EdgeInsets.all(8), child: Text('Log: ${p.relative(r!.logPath!, from: widget.root)}', style: const TextStyle(fontSize: 11))),
        ]),
      ),
    );
  }
}
