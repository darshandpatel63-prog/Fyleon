import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fyleon/core/security/secret_store.dart';
import 'package:fyleon/features/codestudio/github/github_actions.dart';
import 'package:fyleon/features/codestudio/github/github_api.dart';
import 'package:fyleon/features/codestudio/github/github_auth_manager.dart';
import 'package:fyleon/features/codestudio/github/github_credentials.dart';
import 'package:fyleon/features/codestudio/github/github_http.dart';
import 'package:fyleon/features/codestudio/github/github_repos.dart';

class Router implements GitHubHttp {
  Router(this.handler, {this.onDownload});

  final HttpResult Function(String method, String path, Map<String, String> query, Object? body) handler;
  final HttpBytes Function(Uri url)? onDownload;
  final List<String> log = [];
  final List<Object?> bodies = [];
  final List<Map<String, String>> queries = [];

  HttpResult _run(String m, Uri u, Object? body) {
    log.add('$m ${u.path}');
    bodies.add(body);
    queries.add(u.queryParameters);
    return handler(m, u.path, u.queryParameters, body);
  }

  @override
  Future<HttpResult> upload(Uri url, List<int> bytes, {required String contentType, Map<String, String> headers = const {}}) async => throw UnimplementedError();

  @override
  Future<HttpBytes> download(Uri url, {Map<String, String> headers = const {}, int maxBytes = 5 * 1024 * 1024}) async {
    log.add('DOWNLOAD ${url.path}');
    return onDownload!(url);
  }

  @override
  Future<HttpResult> post(Uri url, Map<String, String> form) async => throw StateError('no refresh expected');

  @override
  Future<HttpResult> get(Uri url, {Map<String, String> headers = const {}}) async => _run('GET', url, null);

  @override
  Future<HttpResult> send(String method, Uri url, {Map<String, String> headers = const {}, Object? jsonBody}) async => _run(method, url, jsonBody);
}

HttpResult ok(Object j, [int status = 200]) => j is List ? HttpResult(status, const {}, const {}, list: j) : HttpResult(status, Map<String, dynamic>.from(j as Map), const {});
HttpResult err(int s, [String m = 'nope']) => HttpResult(s, {'message': m}, const {});

Future<GitHubActionsService> service(Router r) async {
  final vault = CredentialVault(MemorySecretStore());
  await vault.save(GitHubCredentials(accessToken: 'ghu_${'a' * 36}', refreshToken: 'ghr_${'a' * 36}', accessExpiresAt: DateTime.now().add(const Duration(hours: 6)), refreshExpiresAt: DateTime.now().add(const Duration(days: 100)), createdAt: DateTime.now()));
  return GitHubActionsService(GitHubApi(GitHubAuthManager(vault: vault, http: r, clientId: () async => 'CID'), r));
}

const repo = GitHubRepo(id: 1, owner: 'octo', name: 'site', isPrivate: true, defaultBranch: 'main', description: '', htmlUrl: '');

Map<String, dynamic> runJson(int id, {String status = 'completed', String? conclusion = 'success', String created = '2026-12-10T10:00:00Z'}) =>
    {'id': id, 'name': 'Build', 'run_number': id, 'status': status, 'conclusion': conclusion, 'event': 'workflow_dispatch', 'head_branch': 'main', 'head_sha': 'abc', 'created_at': created, 'html_url': 'https://github.com/octo/site/actions/runs/$id', 'run_attempt': 1};

void main() {
  group('manual run inputs (parsed from the workflow file)', () {
    test('the real android.yml of this project', () {
      final yaml = File('.github/workflows/android.yml').readAsStringSync();
      expect(hasWorkflowDispatch(yaml), isTrue);
      final inputs = parseDispatchInputs(yaml);
      expect(inputs.map((i) => i.name), ['build_variant', 'app_version', 'draft_release']);
      expect(inputs[0].type, 'choice');
      expect(inputs[0].options, ['release', 'debug']);
      expect(inputs[0].defaultValue, 'release');
      expect(inputs[1].type, 'string');
      expect(inputs[1].defaultValue, matches(RegExp(r'^\d+\.\d+\.\d+$')));
      expect(inputs[2].type, 'boolean');
      expect(inputs[2].defaultValue, 'true');
      expect(inputs[0].description, isNotEmpty);
    });

    test('inline options, quotes, comments, required', () {
      const y = 'on:\n  workflow_dispatch:\n    inputs:\n      env:\n        type: choice\n        options: [dev, \'prod\']\n        default: dev # comment\n        required: true\n';
      final i = parseDispatchInputs(y).single;
      expect(i.options, ['dev', 'prod']);
      expect(i.defaultValue, 'dev');
      expect(i.required, isTrue);
    });

    test('no inputs / no manual trigger', () {
      expect(parseDispatchInputs('on:\n  push:\n  workflow_dispatch:\njobs:\n  a:\n    runs-on: x\n'), isEmpty);
      expect(parseDispatchInputs('on: push\njobs:\n  a:\n'), isEmpty);
      expect(hasWorkflowDispatch('on: push\njobs:\n  a:\n'), isFalse);
      expect(hasWorkflowDispatch('on: [push, workflow_dispatch]\n'), isTrue);
    });
  });

  group('explaining failures (no AI, no network)', () {
    test('error lines from a log', () {
      const log = '2026-12-10T10:00:01.1Z ##[group]Run flutter test\n2026-12-10T10:00:05.0Z Test failed\n2026-12-10T10:00:06.0Z ##[error]Process completed with exit code 1.\n2026-12-10T10:00:06.5Z ##[error]Process completed with exit code 1.\nError: Something broke\n';
      expect(extractLogErrors(log), ['Process completed with exit code 1.', 'Error: Something broke']);
    });

    test('failed job and step', () {
      const jobs = [
        JobInfo(id: 1, name: 'build', status: 'completed', conclusion: 'failure', steps: [StepInfo(1, 'Checkout', 'completed', 'success'), StepInfo(2, 'Analyze', 'completed', 'failure')]),
        JobInfo(id: 2, name: 'lint', status: 'completed', conclusion: 'cancelled', steps: []),
      ];
      final t = describeFailure(jobs);
      expect(t, contains('"build" failed at step 2: "Analyze"'));
      expect(t, contains('"lint" was cancelled'));
    });
  });

  group('downloads stay on GitHub hosts', () {
    test('allowed redirect targets', () {
      expect(isAllowedDownloadHost('codeload.github.com'), isTrue);
      expect(isAllowedDownloadHost('pipelinesghubeus2.actions.githubusercontent.com'), isTrue);
      expect(isAllowedDownloadHost('productionresultssa1.blob.core.windows.net'), isTrue);
      expect(isAllowedDownloadHost('evil.example.com'), isFalse);
      expect(isAllowedDownloadHost('githubusercontent.com.evil.com'), isFalse);
    });
  });

  group('workflows and runs', () {
    test('list workflows', () async {
      final r = Router((m, path, q, b) => ok({'workflows': [{'id': 5, 'name': 'Android', 'path': '.github/workflows/android.yml', 'state': 'active'}, {'id': 6, 'name': 'Old', 'path': '.github/workflows/old.yml', 'state': 'disabled_manually'}]}));
      final w = await (await service(r)).workflows(repo);
      expect(w.map((e) => e.name), ['Android', 'Old']);
      expect(w[0].active, isTrue);
      expect(w[1].active, isFalse);
    });

    test('runs: filters go to GitHub, status and conclusion are read', () async {
      final r = Router((m, path, q, b) => ok({'workflow_runs': [runJson(1), runJson(2, status: 'in_progress', conclusion: null)]}));
      final runs = await (await service(r)).runs(repo, workflowId: 5, event: 'workflow_dispatch', count: 10);
      expect(r.log.single, 'GET /repos/octo/site/actions/workflows/5/runs');
      expect(r.queries.single, {'per_page': '10', 'event': 'workflow_dispatch'});
      expect(runs[0].succeeded, isTrue);
      expect(runs[1].running, isTrue);
      expect(runs[1].conclusion, isNull);
    });

    test('jobs with steps', () async {
      final r = Router((m, path, q, b) => ok({'jobs': [{'id': 9, 'name': 'build', 'status': 'completed', 'conclusion': 'failure', 'steps': [{'number': 1, 'name': 'Checkout', 'status': 'completed', 'conclusion': 'success'}]}]}));
      final jobs = await (await service(r)).jobs(repo, 77);
      expect(jobs.single.steps.single.name, 'Checkout');
      expect(r.log.single, 'GET /repos/octo/site/actions/runs/77/jobs');
    });
  });

  group('starting, cancelling, re-running', () {
    test('dispatch sends ref and inputs, then finds the new run', () async {
      final fresh = DateTime.now().toUtc().add(const Duration(seconds: 1)).toIso8601String();
      final r = Router((m, path, q, b) {
        if (m == 'POST') return ok({}, 204);
        return ok({'workflow_runs': [runJson(10, status: 'queued', conclusion: null, created: fresh)]});
      });
      final run = await (await service(r)).dispatch(repo, 5, 'main', {'build_variant': 'debug'}, pause: Duration.zero);
      expect(run!.id, 10);
      expect(r.log.first, 'POST /repos/octo/site/actions/workflows/5/dispatches');
      expect(r.bodies.first, {'ref': 'main', 'inputs': {'build_variant': 'debug'}});
    });

    test('lost answer: it checks for a new run and never starts a second one', () async {
      final fresh = DateTime.now().toUtc().add(const Duration(seconds: 1)).toIso8601String();
      var posts = 0;
      final r = Router((m, path, q, b) {
        if (m == 'POST') {
          posts++;
          throw const GitHubNetworkException();
        }
        return ok({'workflow_runs': [runJson(11, status: 'in_progress', conclusion: null, created: fresh)]});
      });
      final run = await (await service(r)).dispatch(repo, 5, 'main', {}, pause: Duration.zero);
      expect(run!.id, 11);
      expect(posts, 1);
    });

    test('lost answer and no run appeared: reported, not repeated', () async {
      var posts = 0;
      final r = Router((m, path, q, b) {
        if (m == 'POST') {
          posts++;
          throw const GitHubNetworkException();
        }
        return ok({'workflow_runs': []});
      });
      await expectLater((await service(r)).dispatch(repo, 5, 'main', {}, pause: Duration.zero), throwsA(isA<OutcomeUnknown>()));
      expect(posts, 1);
    });

    test('cancel, re-run all, re-run failed, enable, disable use the documented endpoints', () async {
      final r = Router((m, path, q, b) => ok({}, 202));
      final s = await service(r);
      await s.cancel(repo, 3);
      await s.rerun(repo, 3);
      await s.rerun(repo, 3, failedOnly: true);
      await s.setEnabled(repo, 5, true);
      await s.setEnabled(repo, 5, false);
      expect(r.log, [
        'POST /repos/octo/site/actions/runs/3/cancel',
        'POST /repos/octo/site/actions/runs/3/rerun',
        'POST /repos/octo/site/actions/runs/3/rerun-failed-jobs',
        'PUT /repos/octo/site/actions/workflows/5/enable',
        'PUT /repos/octo/site/actions/workflows/5/disable',
      ]);
    });

    test('a permission problem is explained', () async {
      final r = Router((m, path, q, b) => HttpResult(403, {'message': 'Resource not accessible by integration'}, {'x-accepted-github-permissions': 'actions=write'}));
      try {
        await (await service(r)).cancel(repo, 3);
        fail('should throw');
      } on GitHubApiException catch (e) {
        expect(e.requiredPermissions, 'actions=write');
      }
    });
  });

  group('logs and artifacts', () {
    test('job log is downloaded (not via the JSON path) and long logs keep the tail', () async {
      final big = '${'x' * 500000}\nlast line';
      final r = Router((m, path, q, b) => err(500), onDownload: (u) => HttpBytes(200, utf8.encode(big), const {}));
      final text = await (await service(r)).jobLog(repo, 9);
      expect(r.log.single, 'DOWNLOAD /repos/octo/site/actions/jobs/9/logs');
      expect(text.endsWith('last line'), isTrue);
      expect(text.length, lessThan(420 * 1024));
      expect(text.startsWith('... (earlier lines cut)'), isTrue);
    });

    test('expired log or artifact gives a plain message', () async {
      final r = Router((m, path, q, b) => err(500), onDownload: (u) => const HttpBytes(410, [], {}));
      await expectLater((await service(r)).jobLog(repo, 9), throwsA(predicate((e) => e is GitHubApiException && e.message.contains('no longer available'))));
    });

    test('artifacts list and ZIP download path', () async {
      final r = Router((m, path, q, b) => ok({'artifacts': [{'id': 4, 'name': 'apk', 'size_in_bytes': 1234, 'expired': false}, {'id': 5, 'name': 'old', 'size_in_bytes': 1, 'expired': true}]}), onDownload: (u) => const HttpBytes(200, [80, 75, 3, 4], {}));
      final s = await service(r);
      final a = await s.artifacts(repo, 3);
      expect(a.map((e) => e.expired), [false, true]);
      expect(await s.downloadArtifact(repo, 4), [80, 75, 3, 4]);
      expect(r.log.last, 'DOWNLOAD /repos/octo/site/actions/artifacts/4/zip');
    });
  });
}
