import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute;
import 'package:path/path.dart' as p;

import '../forge/forge_actions.dart';
import 'github_actions.dart';
import 'github_api.dart';
import 'github_backup_plan.dart';
import 'github_backup_scan.dart';
import 'github_collab.dart';
import 'github_errors.dart';
import 'github_releases.dart';
import 'github_repos.dart';

/// The real GitHub side of the Forge actions. It only calls the services that already carry the safety rules
/// (silent token renewal, no blind retry of changes, typed-confirmation guard, redaction). Errors become plain messages.
class GitHubForgeBridge implements ForgeGitHub {
  GitHubForgeBridge(this.api, {required this.isConnected});

  final GitHubApi api;
  final bool Function() isConnected;

  late final _repos = GitHubRepos(api);
  late final _actions = GitHubActionsService(api);
  late final _releases = GitHubReleases(api);
  late final _collab = GitHubCollab(api);

  @override
  bool get connected => isConnected();

  Future<T> _wrap<T>(Future<T> Function() job) async {
    try {
      return await job();
    } on ForgeActionError {
      rethrow;
    } on FileSystemException catch (e) {
      throw ForgeActionError('File problem: ${e.message}');
    } catch (e) {
      throw ForgeActionError(describeGitHubError(e));
    }
  }

  Future<GitHubRepo> _open(String repo) async {
    final parts = repo.split('/');
    return _repos.requireAccess(parts[0], parts[1]);
  }

  @override
  Future<Map<String, String>> backup({required String repo, required String branch, required String sourceAbs, required String message, required void Function(String) log}) => _wrap(() async {
        final r = await _open(repo);
        if (!r.canPush) throw const ForgeActionError('You do not have write access to this repository.');
        final scan = await compute(scanFolderForBackup, sourceAbs);
        final exists = (await _repos.branchHead(r, branch)) != null;
        final remote = await _repos.remoteTree(r, exists ? branch : r.defaultBranch);
        final plan = planBackup(scan.files, remote);
        final skipped = scan.skipped.length + plan.skipped.length;
        log('${plan.added.length} new, ${plan.modified.length} changed, ${plan.unchanged.length} unchanged, $skipped skipped (secrets / generated). Nothing is deleted on GitHub.');
        if (plan.nothingToDo) return {'files': '0', 'commit': '', 'branch': branch, 'url': 'https://github.com/$repo/tree/$branch'};
        final sha = await _repos.commitFiles(r, branch: branch, createFrom: r.defaultBranch, files: {for (final f in plan.changes) f: scan.files[f]!}, message: message);
        log('Committed ${plan.changes.length} file(s) to $branch (${sha.substring(0, 7)}).');
        return {'files': '${plan.changes.length}', 'commit': sha, 'branch': branch, 'url': 'https://github.com/$repo/tree/$branch'};
      });

  @override
  Future<Map<String, String>> dispatch({required String repo, required String workflow, required String ref, required Map<String, String> inputs}) => _wrap(() async {
        final r = await _open(repo);
        final all = await _actions.workflows(r);
        final w = all.where((x) => x.path.split('/').last == workflow || x.path == workflow || x.name == workflow).firstOrNull;
        if (w == null) throw ForgeActionError('No workflow "$workflow" in $repo. Found: ${all.map((x) => x.path.split('/').last).join(', ')}.');
        if (!w.active) throw ForgeActionError('The workflow "${w.name}" is disabled on GitHub.');
        final run = await _actions.dispatch(r, w.id, ref.isEmpty ? r.defaultBranch : ref, inputs);
        if (run == null) throw const ForgeActionError('GitHub accepted the request, but the new run did not show up yet. Check the Actions list in a moment (it was not started twice).');
        return {'run_id': '${run.id}', 'url': run.url};
      });

  @override
  Future<({String status, String? conclusion, String url})> runStatus({required String repo, required String runId}) => _wrap(() async {
        final id = int.tryParse(runId);
        if (id == null) throw ForgeActionError('"$runId" is not a run id.');
        final run = await _actions.run(await _open(repo), id);
        return (status: run.status, conclusion: run.conclusion, url: run.url);
      });

  @override
  Future<String> downloadArtifact({required String repo, required String runId, required String name, required String outputAbs}) => _wrap(() async {
        final id = int.tryParse(runId);
        if (id == null) throw ForgeActionError('"$runId" is not a run id.');
        final r = await _open(repo);
        final list = (await _actions.artifacts(r, id)).where((a) => !a.expired && (name.isEmpty || a.name == name)).toList();
        if (list.isEmpty) throw ForgeActionError(name.isEmpty ? 'This run has no artifacts (or they expired).' : 'No artifact named "$name" in this run (or it expired).');
        final bytes = await _actions.downloadArtifact(r, list.first.id);
        await Directory(p.dirname(outputAbs)).create(recursive: true);
        final tmp = File('$outputAbs.fyleon-tmp');
        await tmp.writeAsBytes(bytes, flush: true);
        await tmp.rename(outputAbs);
        return outputAbs;
      });

  @override
  Future<Map<String, String>> repoStatus({required String repo}) => _wrap(() async {
        final r = await _open(repo);
        final head = await _repos.branchHead(r, r.defaultBranch);
        final runs = await _actions.runs(r, count: 1);
        return {
          'default_branch': r.defaultBranch,
          'head': head ?? '',
          'private': '${r.isPrivate}',
          'last_run_status': runs.isEmpty ? 'none' : runs.first.status,
          'last_run_conclusion': runs.isEmpty ? '' : (runs.first.conclusion ?? ''),
        };
      });

  @override
  Future<Map<String, String>> createRelease({required String repo, required String tag, required String target, required String name, required String notes, required bool draft, String? assetAbs}) => _wrap(() async {
        final r = await _open(repo);
        if (!r.canPush) throw const ForgeActionError('You do not have write access to this repository.');
        final rel = await _releases.create(r, tag: tag, target: target.isEmpty ? r.defaultBranch : target, name: name, body: notes, draft: draft);
        if (assetAbs != null) {
          final bytes = Uint8List.fromList(await File(assetAbs).readAsBytes());
          if (bytes.length > 100 * 1024 * 1024) throw const ForgeActionError('The file is over 100 MB; the release was created without it.');
          await _releases.uploadAsset(r, rel, p.basename(assetAbs), bytes);
        }
        return {'id': '${rel.id}', 'url': rel.url, 'tag': rel.tag};
      });

  @override
  Future<Map<String, String>> createIssue({required String repo, required String title, required String body}) => _wrap(() async {
        final i = await _collab.createIssue(await _open(repo), title: title, body: body);
        return {'number': '${i.number}', 'url': i.url};
      });
}
