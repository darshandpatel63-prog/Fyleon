import 'dart:convert';

import 'github_api.dart';
import 'github_http.dart';
import 'github_repos.dart';

/// CS8: GitHub Actions through the official REST API (needs the app permissions Actions + Workflows + Contents).
/// Native GitHub workflows only (.github/workflows/*.yml|yaml). Fyleon Forge is a different engine (CS11).

class WorkflowInfo {
  const WorkflowInfo({required this.id, required this.name, required this.path, required this.state});

  final int id;
  final String name;
  final String path;
  final String state; // active | disabled_manually | ...

  bool get active => state == 'active';

  static WorkflowInfo? fromJson(Object? j) {
    if (j is! Map || j['id'] is! num) return null;
    return WorkflowInfo(id: (j['id'] as num).toInt(), name: '${j['name']}', path: '${j['path']}', state: '${j['state']}');
  }
}

class WorkflowRun {
  const WorkflowRun({required this.id, required this.name, required this.number, required this.status, required this.conclusion, required this.event, required this.branch, required this.sha, required this.createdAt, required this.url, required this.attempt});

  final int id;
  final String name;
  final int number;
  final String status; // queued | in_progress | completed ...
  final String? conclusion; // success | failure | cancelled | skipped | timed_out ... (null while running)
  final String event;
  final String branch;
  final String sha;
  final String createdAt;
  final String url;
  final int attempt;

  bool get running => status != 'completed';
  bool get succeeded => conclusion == 'success';

  static WorkflowRun? fromJson(Object? j) {
    if (j is! Map || j['id'] is! num) return null;
    return WorkflowRun(
      id: (j['id'] as num).toInt(),
      name: '${j['name'] ?? j['display_title'] ?? ''}',
      number: (j['run_number'] as num?)?.toInt() ?? 0,
      status: '${j['status']}',
      conclusion: j['conclusion'] as String?,
      event: '${j['event']}',
      branch: '${j['head_branch'] ?? ''}',
      sha: '${j['head_sha'] ?? ''}',
      createdAt: '${j['created_at'] ?? ''}',
      url: '${j['html_url'] ?? ''}',
      attempt: (j['run_attempt'] as num?)?.toInt() ?? 1,
    );
  }
}

class StepInfo {
  const StepInfo(this.number, this.name, this.status, this.conclusion);

  final int number;
  final String name;
  final String status;
  final String? conclusion;
}

class JobInfo {
  const JobInfo({required this.id, required this.name, required this.status, required this.conclusion, required this.steps});

  final int id;
  final String name;
  final String status;
  final String? conclusion;
  final List<StepInfo> steps;

  static JobInfo? fromJson(Object? j) {
    if (j is! Map || j['id'] is! num) return null;
    final steps = <StepInfo>[
      for (final s in (j['steps'] is List ? j['steps'] as List : const []))
        if (s is Map) StepInfo((s['number'] as num?)?.toInt() ?? 0, '${s['name']}', '${s['status']}', s['conclusion'] as String?),
    ];
    return JobInfo(id: (j['id'] as num).toInt(), name: '${j['name']}', status: '${j['status']}', conclusion: j['conclusion'] as String?, steps: steps);
  }
}

class ArtifactInfo {
  const ArtifactInfo({required this.id, required this.name, required this.size, required this.expired});

  final int id;
  final String name;
  final int size;
  final bool expired;
}

// ------------------------------------------------------------------ pure helpers (tested)

/// One input of a manual (workflow_dispatch) workflow.
class DispatchInput {
  const DispatchInput({required this.name, this.description = '', this.type = 'string', this.defaultValue = '', this.required = false, this.options = const []});

  final String name;
  final String description;
  final String type; // string | boolean | choice | number | environment
  final String defaultValue;
  final bool required;
  final List<String> options;
}

bool hasWorkflowDispatch(String yaml) => RegExp(r'^\s*(?:on:\s*)?(?:-\s*)?workflow_dispatch\b|\bworkflow_dispatch\b\s*[:,\]]', multiLine: true).hasMatch(yaml);

String _unquote(String v) {
  var s = v.trim();
  final hash = RegExp(r'\s+#').firstMatch(s);
  if (hash != null && !(s.startsWith("'") || s.startsWith('"'))) s = s.substring(0, hash.start).trim();
  if (s.length >= 2 && ((s.startsWith("'") && s.endsWith("'")) || (s.startsWith('"') && s.endsWith('"')))) s = s.substring(1, s.length - 1);
  return s;
}

int _indent(String l) => l.length - l.trimLeft().length;

/// Reads `on: workflow_dispatch: inputs:` of a workflow file (simple block YAML, as GitHub workflows are written).
/// Returns [] when there are no inputs. It does not execute or fully validate YAML.
List<DispatchInput> parseDispatchInputs(String yaml) {
  final lines = yaml.replaceAll('\r', '').split('\n');
  var wd = lines.indexWhere((l) => RegExp(r'^\s*workflow_dispatch\s*:').hasMatch(l));
  if (wd < 0) return const [];
  final wdIndent = _indent(lines[wd]);
  var inputsAt = -1;
  for (var i = wd + 1; i < lines.length; i++) {
    final l = lines[i];
    if (l.trim().isEmpty || l.trimLeft().startsWith('#')) continue;
    if (_indent(l) <= wdIndent) break;
    if (RegExp(r'^\s*inputs\s*:').hasMatch(l)) {
      inputsAt = i;
      break;
    }
  }
  if (inputsAt < 0) return const [];
  final inputsIndent = _indent(lines[inputsAt]);
  final out = <DispatchInput>[];
  int? nameIndent;
  String? name;
  var desc = '';
  var type = 'string';
  var def = '';
  var req = false;
  var options = <String>[];
  var inOptions = false;

  void flush() {
    if (name != null) out.add(DispatchInput(name: name!, description: desc, type: type, defaultValue: def, required: req, options: options));
    name = null;
    desc = '';
    type = 'string';
    def = '';
    req = false;
    options = <String>[];
    inOptions = false;
  }

  for (var i = inputsAt + 1; i < lines.length; i++) {
    final l = lines[i];
    if (l.trim().isEmpty || l.trimLeft().startsWith('#')) continue;
    final ind = _indent(l);
    if (ind <= inputsIndent) break;
    nameIndent ??= ind;
    final t = l.trim();
    if (ind == nameIndent) {
      flush();
      final m = RegExp(r'^([A-Za-z0-9_\-]+)\s*:').firstMatch(t);
      if (m != null) name = m.group(1);
      continue;
    }
    if (name == null) continue;
    if (inOptions && t.startsWith('- ')) {
      options.add(_unquote(t.substring(2)));
      continue;
    }
    inOptions = false;
    final kv = RegExp(r'^([A-Za-z_]+)\s*:\s*(.*)$').firstMatch(t);
    if (kv == null) continue;
    final v = kv.group(2)!;
    switch (kv.group(1)) {
      case 'description':
        desc = _unquote(v);
      case 'type':
        type = _unquote(v);
      case 'default':
        def = _unquote(v);
      case 'required':
        req = _unquote(v) == 'true';
      case 'options':
        inOptions = true;
        final inline = RegExp(r'^\[(.*)\]$').firstMatch(v.trim());
        if (inline != null) {
          options.addAll(inline.group(1)!.split(',').map(_unquote).where((e) => e.isNotEmpty));
          inOptions = false;
        }
    }
  }
  flush();
  return out;
}

/// Plain-language problem lines from a job log (no AI, no network): GitHub marks failures as "##[error]".
List<String> extractLogErrors(String log, {int max = 15}) {
  final out = <String>[];
  final ts = RegExp(r'^\d{4}-\d\d-\d\dT[\d:.]+Z\s*');
  for (final raw in log.split('\n')) {
    final line = raw.replaceFirst(ts, '').trimRight();
    String? msg;
    if (line.contains('##[error]')) {
      msg = line.substring(line.indexOf('##[error]') + 9).trim();
    } else if (RegExp(r'^(error|fatal)[: ]', caseSensitive: false).hasMatch(line)) {
      msg = line;
    }
    if (msg != null && msg.isNotEmpty && !out.contains(msg)) out.add(msg);
    if (out.length >= max) break;
  }
  return out;
}

/// Short human explanation for a failed run, built from job / step states.
String describeFailure(List<JobInfo> jobs) {
  final b = StringBuffer();
  for (final j in jobs) {
    if (j.conclusion == 'failure' || j.conclusion == 'timed_out') {
      final step = j.steps.where((s) => s.conclusion == 'failure' || s.conclusion == 'timed_out').firstOrNull;
      b.writeln('Job "${j.name}" failed${step == null ? '' : ' at step ${step.number}: "${step.name}"'}.');
    } else if (j.conclusion == 'cancelled') {
      b.writeln('Job "${j.name}" was cancelled.');
    }
  }
  return b.toString().trim();
}

// ------------------------------------------------------------------ service

class GitHubActionsService {
  GitHubActionsService(this.api);

  final GitHubApi api;

  Future<List<WorkflowInfo>> workflows(GitHubRepo repo) async {
    final r = await api.get('/repos/${repo.fullName}/actions/workflows', query: {'per_page': '100'});
    final l = r.json['workflows'];
    return l is! List ? const [] : l.map(WorkflowInfo.fromJson).whereType<WorkflowInfo>().toList();
  }

  Future<List<WorkflowRun>> runs(GitHubRepo repo, {int? workflowId, String? branch, String? event, int count = 30}) async {
    final path = workflowId == null ? '/repos/${repo.fullName}/actions/runs' : '/repos/${repo.fullName}/actions/workflows/$workflowId/runs';
    final r = await api.get(path, query: {'per_page': '$count', if (branch != null) 'branch': branch, if (event != null) 'event': event});
    final l = r.json['workflow_runs'];
    return l is! List ? const [] : l.map(WorkflowRun.fromJson).whereType<WorkflowRun>().toList();
  }

  Future<WorkflowRun> run(GitHubRepo repo, int runId) async {
    final r = await api.get('/repos/${repo.fullName}/actions/runs/$runId');
    return WorkflowRun.fromJson(r.json) ?? (throw const GitHubApiException(200, 'GitHub did not answer as expected.'));
  }

  Future<List<JobInfo>> jobs(GitHubRepo repo, int runId) async {
    final r = await api.get('/repos/${repo.fullName}/actions/runs/$runId/jobs', query: {'per_page': '100', 'filter': 'latest'});
    final l = r.json['jobs'];
    return l is! List ? const [] : l.map(JobInfo.fromJson).whereType<JobInfo>().toList();
  }

  /// Log text of one job. Only the LAST 400 KB are kept when it is longer (phones).
  Future<String> jobLog(GitHubRepo repo, int jobId) async {
    final bytes = await api.download('/repos/${repo.fullName}/actions/jobs/$jobId/logs', maxBytes: 20 * 1024 * 1024);
    final text = utf8.decode(bytes, allowMalformed: true);
    const keep = 400 * 1024;
    return text.length > keep ? '... (earlier lines cut)\n${text.substring(text.length - keep)}' : text;
  }

  Future<void> cancel(GitHubRepo repo, int runId) => api.request('POST', '/repos/${repo.fullName}/actions/runs/$runId/cancel');

  Future<void> rerun(GitHubRepo repo, int runId, {bool failedOnly = false}) =>
      api.request('POST', '/repos/${repo.fullName}/actions/runs/$runId/${failedOnly ? 'rerun-failed-jobs' : 'rerun'}');

  Future<void> setEnabled(GitHubRepo repo, int workflowId, bool enabled) => api.request('PUT', '/repos/${repo.fullName}/actions/workflows/$workflowId/${enabled ? 'enable' : 'disable'}');

  /// Starts a manual run. GitHub answers 204 without a run id, so afterwards the newest `workflow_dispatch` run of this workflow
  /// created after the start is looked up. A lost answer is NOT repeated: it first checks whether a run appeared.
  Future<WorkflowRun?> dispatch(GitHubRepo repo, int workflowId, String ref, Map<String, String> inputs, {DateTime? now, Duration pause = const Duration(seconds: 2)}) async {
    final started = (now ?? DateTime.now()).toUtc().subtract(const Duration(seconds: 5));
    Future<WorkflowRun?> find() async {
      for (var attempt = 0; attempt < 4; attempt++) {
        final list = await runs(repo, workflowId: workflowId, event: 'workflow_dispatch', count: 5);
        for (final r in list) {
          final t = DateTime.tryParse(r.createdAt);
          if (t != null && t.isAfter(started)) return r;
        }
        await Future<void>.delayed(pause);
      }
      return null;
    }

    try {
      await api.request('POST', '/repos/${repo.fullName}/actions/workflows/$workflowId/dispatches', json: {'ref': ref, if (inputs.isNotEmpty) 'inputs': inputs});
    } on OutcomeUnknown {
      final found = await find();
      if (found != null) return found; // it did start
      rethrow;
    }
    return find();
  }

  Future<List<ArtifactInfo>> artifacts(GitHubRepo repo, int runId) async {
    final r = await api.get('/repos/${repo.fullName}/actions/runs/$runId/artifacts', query: {'per_page': '100'});
    final l = r.json['artifacts'];
    if (l is! List) return const [];
    return [
      for (final a in l)
        if (a is Map && a['id'] is num) ArtifactInfo(id: (a['id'] as num).toInt(), name: '${a['name']}', size: (a['size_in_bytes'] as num?)?.toInt() ?? 0, expired: a['expired'] == true),
    ];
  }

  /// ZIP bytes of an artifact (limit 100 MB).
  Future<List<int>> downloadArtifact(GitHubRepo repo, int artifactId) => api.download('/repos/${repo.fullName}/actions/artifacts/$artifactId/zip', maxBytes: 100 * 1024 * 1024);
}
