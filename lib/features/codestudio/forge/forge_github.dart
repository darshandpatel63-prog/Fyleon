import 'dart:io';

import 'package:path/path.dart' as p;

import 'forge_actions.dart';

/// Fyleon Actions that talk to GitHub. They are labelled GITHUB in the run log and report, need the workflow permission
/// "github: read" or "github: write", and never run without a connected account. Local steps never need any of this.
/// If GitHub is not connected, only these steps fail; the local steps of the same workflow still work.

final _repoRe = RegExp(r'^[A-Za-z0-9][A-Za-z0-9-]{0,38}/[A-Za-z0-9._-]{1,100}$');

String _repo(ForgeActionCall c) {
  final r = c.arg('repo').trim();
  if (!_repoRe.hasMatch(r)) throw ForgeActionError('"repo" must look like owner/name (you wrote "$r").');
  return r;
}

ForgeGitHub _gh(ForgeActionCall c) {
  final g = c.github;
  if (g == null || !g.connected) {
    throw const ForgeActionError('GitHub is not connected. Open Code Studio > GitHub and connect, then run this again. Local steps do not need GitHub.');
  }
  return g;
}

class GithubBackupAction extends ForgeAction {
  @override
  String get id => 'fyleon/github-backup@v1';
  @override
  String get summary => 'Uploads the project folder to a branch of your repository as ONE commit (secrets and generated folders are skipped, nothing is deleted on GitHub).';
  @override
  List<String> get inputsHelp => ['repo - owner/name (required)', 'branch - default fyleon-backup/<project>, created if missing', 'source - folder (default ".")', 'message - commit message'];
  @override
  bool get writes => false;
  @override
  String? get githubLevel => 'write';

  @override
  Future<Map<String, String>> run(ForgeActionCall c) async {
    final src = resolveInside(c.workspace, c.arg('source', fallback: '.'));
    final name = p.basename(c.workspace).toLowerCase().replaceAll(RegExp(r'[^a-z0-9._-]+'), '-');
    return _gh(c).backup(repo: _repo(c), branch: c.arg('branch', fallback: 'fyleon-backup/${name.isEmpty ? 'project' : name}'), sourceAbs: src, message: c.arg('message', fallback: 'Fyleon backup'), log: (m) => c.log('[GITHUB] $m'));
  }
}

class GithubTriggerWorkflowAction extends ForgeAction {
  @override
  String get id => 'fyleon/github-trigger-workflow@v1';
  @override
  String get summary => 'Starts a GitHub Actions workflow (it must have a manual trigger).';
  @override
  List<String> get inputsHelp => ['repo - owner/name (required)', 'workflow - file name such as android.yml, or its name (required)', 'ref - branch or tag (default: the default branch)', 'input_<name> - workflow input, for example input_build_variant: debug'];
  @override
  bool get writes => false;
  @override
  String? get githubLevel => 'write';

  @override
  Future<Map<String, String>> run(ForgeActionCall c) async {
    final inputs = {for (final e in c.args.entries) if (e.key.startsWith('input_')) e.key.substring(6): e.value};
    final out = await _gh(c).dispatch(repo: _repo(c), workflow: c.arg('workflow'), ref: c.args['ref'] ?? '', inputs: inputs);
    c.log('[GITHUB] Started run ${out['run_id']}: ${out['url']}');
    return out;
  }
}

class GithubRunResultAction extends ForgeAction {
  @override
  String get id => 'fyleon/github-run-result@v1';
  @override
  String get summary => 'Reads the result of a GitHub run, and waits for it to finish.';
  @override
  List<String> get inputsHelp => ['repo - owner/name (required)', 'run_id - for example \${{ steps.build.outputs.run_id }} (required)', 'wait - "true" (default) waits until it is done', 'timeout_minutes - how long to wait (default 20)', 'poll_seconds - how often to ask (default 15, at least 5)', 'fail_on_failure - "true" (default): this step fails when the run did not succeed'];
  @override
  bool get writes => false;
  @override
  String? get githubLevel => 'read';

  @override
  Future<Map<String, String>> run(ForgeActionCall c) async {
    final gh = _gh(c);
    final repo = _repo(c);
    final runId = c.arg('run_id');
    final wait = c.args['wait'] != 'false';
    final timeout = Duration(minutes: (int.tryParse(c.args['timeout_minutes'] ?? '') ?? 20).clamp(1, 120));
    final poll = Duration(seconds: (int.tryParse(c.args['poll_seconds'] ?? '') ?? 15).clamp(5, 120));
    final failOnFailure = c.args['fail_on_failure'] != 'false';
    final started = c.now();
    String? last;
    while (true) {
      final s = await gh.runStatus(repo: repo, runId: runId);
      if (s.status != last) {
        c.log('[GITHUB] Run $runId: ${s.status.replaceAll('_', ' ')}${s.conclusion == null ? '' : ' (${s.conclusion})'}');
        last = s.status;
      }
      if (s.status == 'completed') {
        if (failOnFailure && s.conclusion != 'success') throw ForgeActionError('The GitHub run ended with "${s.conclusion}". See ${s.url}');
        return {'status': s.status, 'conclusion': s.conclusion ?? '', 'url': s.url};
      }
      if (!wait) return {'status': s.status, 'conclusion': '', 'url': s.url};
      if (c.cancelled?.call() ?? false) throw const ForgeActionError('Stopped while waiting for GitHub. The run on GitHub keeps going.');
      if (c.now().difference(started) > timeout) throw ForgeActionError('Still not finished after ${timeout.inMinutes} minutes. The run on GitHub keeps going: ${s.url}');
      await c.sleep(poll);
    }
  }
}

class GithubDownloadArtifactAction extends ForgeAction {
  @override
  String get id => 'fyleon/github-download-artifact@v1';
  @override
  String get summary => 'Downloads a result file (artifact) of a GitHub run into the project (up to 100 MB).';
  @override
  List<String> get inputsHelp => ['repo - owner/name (required)', 'run_id - (required)', 'name - artifact name (default: the first one)', 'output - file in the project (default .fyleon/forge/artifacts/<name>.zip)', 'overwrite - "true" to replace'];
  @override
  bool get writes => true;
  @override
  String? get githubLevel => 'read';

  @override
  Future<Map<String, String>> run(ForgeActionCall c) async {
    final name = c.args['name'] ?? '';
    final rel = c.arg('output', fallback: '.fyleon/forge/artifacts/${name.isEmpty ? 'artifact' : name.replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '-')}.zip');
    final out = resolveInside(c.workspace, rel);
    if (File(out).existsSync() && !c.flag('overwrite')) throw ForgeActionError('"$rel" already exists. Add "overwrite: true" to replace it.');
    final path = await _gh(c).downloadArtifact(repo: _repo(c), runId: c.arg('run_id'), name: name, outputAbs: out);
    c.log('[GITHUB] Artifact saved: ${p.relative(path, from: c.workspace)}');
    return {'path': p.relative(path, from: c.workspace).replaceAll('\\', '/')};
  }
}

class GithubRepoStatusAction extends ForgeAction {
  @override
  String get id => 'fyleon/github-repo-status@v1';
  @override
  String get summary => 'Reads the default branch, latest commit and the latest Actions run of a repository.';
  @override
  List<String> get inputsHelp => ['repo - owner/name (required)'];
  @override
  bool get writes => false;
  @override
  String? get githubLevel => 'read';

  @override
  Future<Map<String, String>> run(ForgeActionCall c) async {
    final out = await _gh(c).repoStatus(repo: _repo(c));
    for (final e in out.entries) {
      c.log('[GITHUB] ${e.key}: ${e.value}');
    }
    return out;
  }
}

class GithubCreateReleaseAction extends ForgeAction {
  @override
  String get id => 'fyleon/github-create-release@v1';
  @override
  String get summary => 'Creates a release (a draft by default) and can upload one file, such as an APK.';
  @override
  List<String> get inputsHelp => ['repo - owner/name (required)', 'tag - for example v1.0.0 (required, must not have a release yet)', 'target - branch (default: the default branch)', 'name, notes', 'draft - "true" (default) keeps it private until you publish', 'asset - file in the project to upload'];
  @override
  bool get writes => false;
  @override
  String? get githubLevel => 'write';

  @override
  Future<Map<String, String>> run(ForgeActionCall c) async {
    String? asset;
    final a = c.args['asset'];
    if (a != null && a.isNotEmpty) {
      asset = resolveInside(c.workspace, a);
      if (!File(asset).existsSync()) throw ForgeActionError('"$a" does not exist.');
    }
    return _gh(c).createRelease(repo: _repo(c), tag: c.arg('tag'), target: c.args['target'] ?? '', name: c.args['name'] ?? '', notes: c.args['notes'] ?? '', draft: c.args['draft'] != 'false', assetAbs: asset);
  }
}

class GithubCreateIssueAction extends ForgeAction {
  @override
  String get id => 'fyleon/github-create-issue@v1';
  @override
  String get summary => 'Creates an issue in a repository.';
  @override
  List<String> get inputsHelp => ['repo - owner/name (required)', 'title - (required)', 'body'];
  @override
  bool get writes => false;
  @override
  String? get githubLevel => 'write';

  @override
  Future<Map<String, String>> run(ForgeActionCall c) => _gh(c).createIssue(repo: _repo(c), title: c.arg('title'), body: c.args['body'] ?? '');
}

List<ForgeAction> githubForgeActions() => [GithubBackupAction(), GithubTriggerWorkflowAction(), GithubRunResultAction(), GithubDownloadArtifactAction(), GithubRepoStatusAction(), GithubCreateReleaseAction(), GithubCreateIssueAction()];
