import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fyleon/core/security/secret_store.dart';
import 'package:fyleon/features/codestudio/forge/forge_actions.dart';
import 'package:fyleon/features/codestudio/forge/forge_model.dart';
import 'package:fyleon/features/codestudio/forge/forge_parser.dart';
import 'package:fyleon/features/codestudio/forge/forge_runner.dart';
import 'package:fyleon/features/codestudio/github/github_api.dart';
import 'package:fyleon/features/codestudio/github/github_auth_manager.dart';
import 'package:fyleon/features/codestudio/github/github_credentials.dart';
import 'package:fyleon/features/codestudio/github/github_forge_bridge.dart';
import 'package:fyleon/features/codestudio/github/github_http.dart';

final known = defaultForgeRegistry().ids;
const header = 'schema: fyleon.forge/v1\nname: T\n';

class FakeGitHub implements ForgeGitHub {
  FakeGitHub({this.connected = true, List<({String status, String? conclusion})>? statuses}) : _statuses = statuses ?? [(status: 'completed', conclusion: 'success')];

  @override
  bool connected;

  final List<({String status, String? conclusion})> _statuses;
  final List<String> calls = [];
  Map<String, String>? lastDispatchInputs;
  String? lastBackupBranch;
  String? lastBackupSource;
  String? lastRelease;

  @override
  Future<Map<String, String>> backup({required String repo, required String branch, required String sourceAbs, required String message, required void Function(String) log}) async {
    calls.add('backup $repo');
    lastBackupBranch = branch;
    lastBackupSource = sourceAbs;
    log('1 new, 0 changed');
    return {'files': '1', 'commit': 'abc', 'branch': branch, 'url': 'u'};
  }

  @override
  Future<Map<String, String>> dispatch({required String repo, required String workflow, required String ref, required Map<String, String> inputs}) async {
    calls.add('dispatch $repo $workflow');
    lastDispatchInputs = inputs;
    return {'run_id': '42', 'url': 'https://github.com/$repo/actions/runs/42'};
  }

  var _poll = 0;

  @override
  Future<({String status, String? conclusion, String url})> runStatus({required String repo, required String runId}) async {
    calls.add('status $runId');
    final s = _statuses[_poll < _statuses.length ? _poll : _statuses.length - 1];
    _poll++;
    return (status: s.status, conclusion: s.conclusion, url: 'https://github.com/$repo/actions/runs/$runId');
  }

  @override
  Future<String> downloadArtifact({required String repo, required String runId, required String name, required String outputAbs}) async {
    calls.add('artifact $runId');
    Directory(File(outputAbs).parent.path).createSync(recursive: true);
    File(outputAbs).writeAsStringSync('zip');
    return outputAbs;
  }

  @override
  Future<Map<String, String>> repoStatus({required String repo}) async => {'default_branch': 'main', 'head': 'abc', 'last_run_status': 'completed'};

  @override
  Future<Map<String, String>> createRelease({required String repo, required String tag, required String target, required String name, required String notes, required bool draft, String? assetAbs}) async {
    calls.add('release $tag draft=$draft');
    lastRelease = assetAbs;
    return {'id': '1', 'url': 'u', 'tag': tag};
  }

  @override
  Future<Map<String, String>> createIssue({required String repo, required String title, required String body}) async => {'number': '7', 'url': 'u'};
}

void main() {
  late Directory ws;
  setUp(() => ws = Directory.systemTemp.createTempSync('fyleon_forge_gh_'));
  tearDown(() => ws.deleteSync(recursive: true));

  ForgeParseResult parse(String t) => parseForge(t, knownActions: known);

  group('GitHub permission rules in the workflow file', () {
    test('write actions need github: write, read actions need read or write', () {
      String wf(String perms, String uses) => '${header}permissions: { $perms }\njobs:\n  a:\n    steps:\n      - uses: $uses\n        with: { repo: o/r, run_id: "1", title: t, tag: v1, workflow: a.yml }\n';
      expect(parse(wf('workspace: read-write', 'fyleon/github-backup@v1')).valid, isFalse);
      expect(parse(wf('github: read', 'fyleon/github-backup@v1')).valid, isFalse);
      expect(parse(wf('github: write', 'fyleon/github-backup@v1')).valid, isTrue);
      expect(parse(wf('workspace: read', 'fyleon/github-run-result@v1')).valid, isFalse);
      expect(parse(wf('github: read', 'fyleon/github-run-result@v1')).valid, isTrue);
      expect(parse(wf('github: write', 'fyleon/github-run-result@v1')).valid, isTrue);
      expect(parse(wf('github: write', 'fyleon/github-trigger-workflow@v1')).valid, isTrue);
      expect(parse(wf('github: read', 'fyleon/github-trigger-workflow@v1')).valid, isFalse);
      // downloading an artifact writes a file too
      expect(parse(wf('github: read', 'fyleon/github-download-artifact@v1')).valid, isFalse);
      expect(parse(wf('github: read, workspace: read-write', 'fyleon/github-download-artifact@v1')).valid, isTrue);
    });

    test('the github permission no longer gives a "not available" warning', () {
      final r = parse('${header}permissions: { github: read }\njobs:\n  a:\n    steps:\n      - uses: fyleon/github-repo-status@v1\n        with: { repo: o/r }\n');
      expect(r.valid, isTrue, reason: r.issues.join('\n'));
      expect(r.issues.where((i) => i.message.contains('GitHub access are not available')), isEmpty);
    });
  });

  group('running GitHub steps', () {
    ForgeWorkflow wf(String yaml) {
      final r = parse(yaml);
      expect(r.valid, isTrue, reason: r.issues.join('\n'));
      return r.workflow!;
    }

    const flow = '''
schema: fyleon.forge/v1
name: Build on GitHub
permissions: { workspace: read-write, github: write }
inputs:
  repo: { type: string, required: true }
jobs:
  build:
    steps:
      - id: start
        uses: fyleon/github-trigger-workflow@v1
        with:
          repo: "\${{ inputs.repo }}"
          workflow: android.yml
          input_build_variant: debug
          input_app_version: "0.8.1"
      - id: result
        uses: fyleon/github-run-result@v1
        with:
          repo: "\${{ inputs.repo }}"
          run_id: "\${{ steps.start.outputs.run_id }}"
      - uses: fyleon/github-download-artifact@v1
        with:
          repo: "\${{ inputs.repo }}"
          run_id: "\${{ steps.start.outputs.run_id }}"
          name: apk
''';

    test('trigger -> wait -> download: outputs flow, inputs are passed, steps are labelled GITHUB', () async {
      final gh = FakeGitHub(statuses: [(status: 'queued', conclusion: null), (status: 'in_progress', conclusion: null), (status: 'completed', conclusion: 'success')]);
      final rep = await ForgeRunner().run(wf(flow), workspace: ws.path, inputs: {'repo': 'octo/site'}, github: gh, githubWritesConfirmed: true, persistLog: false, sleep: (_) async {});
      expect(rep.success, isTrue, reason: rep.steps.map((s) => '${s.name}: ${s.message}').join('\n'));
      expect(gh.lastDispatchInputs, {'build_variant': 'debug', 'app_version': '0.8.1'});
      expect(gh.calls, ['dispatch octo/site android.yml', 'status 42', 'status 42', 'status 42', 'artifact 42']);
      expect(rep.steps.every((s) => s.remote), isTrue);
      expect(File('${ws.path}/.fyleon/forge/artifacts/apk.zip').existsSync(), isTrue);
    });

    test('a failed GitHub run fails the step with the link; wait:false just reports', () async {
      final bad = FakeGitHub(statuses: [(status: 'completed', conclusion: 'failure')]);
      final w = wf('${header}permissions: { github: read }\njobs:\n  a:\n    steps:\n      - uses: fyleon/github-run-result@v1\n        with: { repo: o/r, run_id: "9" }\n');
      final rep = await ForgeRunner().run(w, workspace: ws.path, github: bad, persistLog: false, sleep: (_) async {});
      expect(rep.success, isFalse);
      expect(rep.steps.single.message, contains('failure'));
      expect(rep.steps.single.message, contains('actions/runs/9'));

      final running = FakeGitHub(statuses: [(status: 'in_progress', conclusion: null)]);
      final w2 = wf('${header}permissions: { github: read }\njobs:\n  a:\n    steps:\n      - id: r\n        uses: fyleon/github-run-result@v1\n        with: { repo: o/r, run_id: "9", wait: "false" }\n');
      final rep2 = await ForgeRunner().run(w2, workspace: ws.path, github: running, persistLog: false);
      expect(rep2.success, isTrue);
      expect(running.calls, ['status 9']);
    });

    test('waiting stops when the user cancels, and after the time limit', () async {
      final slow = FakeGitHub(statuses: [(status: 'in_progress', conclusion: null)]);
      final w = wf('${header}permissions: { github: read }\njobs:\n  a:\n    steps:\n      - uses: fyleon/github-run-result@v1\n        with: { repo: o/r, run_id: "9", timeout_minutes: "1" }\n');
      var asked = 0;
      final cancelled = await ForgeRunner().run(w, workspace: ws.path, github: slow, persistLog: false, sleep: (_) async {}, cancelled: () => ++asked > 3);
      expect(cancelled.cancelled || cancelled.steps.any((s) => (s.message).contains('Stopped while waiting')), isTrue);

      var t = DateTime(2026, 12, 10, 8);
      final timedOut = await ForgeRunner(now: () => t = t.add(const Duration(minutes: 2))).run(w, workspace: ws.path, github: FakeGitHub(statuses: [(status: 'in_progress', conclusion: null)]), persistLog: false, sleep: (_) async {});
      expect(timedOut.success, isFalse);
    });

    test('GitHub not connected: only the GitHub step fails, local steps still work', () async {
      final w = wf('${header}permissions: { workspace: read-write, github: write }\njobs:\n  a:\n    steps:\n      - uses: fyleon/validate-json@v1\n      - name: upload\n        uses: fyleon/github-backup@v1\n        with: { repo: o/r }\n        continue-on-error: true\n      - name: after\n        uses: fyleon/checksum@v1\n');
      final rep = await ForgeRunner().run(w, workspace: ws.path, github: FakeGitHub(connected: false), githubWritesConfirmed: true, persistLog: false);
      final by = {for (final s in rep.steps) s.name: s};
      expect(by['upload']!.status, StepStatus.failed);
      expect(by['upload']!.message, contains('not connected'));
      expect(by['after']!.status, StepStatus.success);
      expect(rep.success, isTrue);
      final none = await ForgeRunner().run(w, workspace: ws.path, persistLog: false);
      expect(none.steps.firstWhere((s) => s.name == 'upload').message, contains('not connected'));
    });

    test('steps that change GitHub need the confirmation from the Run dialog; read steps do not', () async {
      final gh = FakeGitHub();
      final write = wf('${header}permissions: { github: write }\njobs:\n  a:\n    steps:\n      - uses: fyleon/github-create-issue@v1\n        with: { repo: o/r, title: hi }\n');
      final rep = await ForgeRunner().run(write, workspace: ws.path, github: gh, persistLog: false);
      expect(rep.success, isFalse);
      expect(rep.steps.single.message, contains('needs your confirmation'));
      expect(gh.calls, isEmpty);
      final okRun = await ForgeRunner().run(write, workspace: ws.path, github: gh, githubWritesConfirmed: true, persistLog: false);
      expect(okRun.success, isTrue);
      final read = wf('${header}permissions: { github: read }\njobs:\n  a:\n    steps:\n      - uses: fyleon/github-repo-status@v1\n        with: { repo: o/r }\n');
      expect((await ForgeRunner().run(read, workspace: ws.path, github: gh, persistLog: false)).success, isTrue);
    });

    test('the runner re-checks permissions even when the file was not validated', () async {
      final r = parse('${header}permissions: { github: read }\njobs:\n  a:\n    steps:\n      - uses: fyleon/github-create-issue@v1\n        with: { repo: o/r, title: hi }\n');
      expect(r.valid, isFalse);
      final gh = FakeGitHub();
      final rep = await ForgeRunner().run(r.workflow!, workspace: ws.path, github: gh, githubWritesConfirmed: true, persistLog: false);
      expect(rep.success, isFalse);
      expect(gh.calls, isEmpty);
    });

    test('backup: default branch name, source stays inside the project, repo must look like owner/name', () async {
      File('${ws.path}/a.txt').writeAsStringSync('a');
      final gh = FakeGitHub();
      final w = wf('${header}permissions: { github: write }\njobs:\n  a:\n    steps:\n      - uses: fyleon/github-backup@v1\n        with: { repo: octo/site }\n');
      final rep = await ForgeRunner().run(w, workspace: ws.path, github: gh, githubWritesConfirmed: true, persistLog: false);
      expect(rep.success, isTrue);
      expect(gh.lastBackupBranch, startsWith('fyleon-backup/fyleon_forge_gh'));
      expect(gh.lastBackupSource, ws.path);
      for (final withArgs in ['{ repo: octo/site, source: ../other }', '{ repo: "not a repo" }']) {
        final bad = wf('${header}permissions: { github: write }\njobs:\n  a:\n    steps:\n      - uses: fyleon/github-backup@v1\n        with: $withArgs\n');
        final r = await ForgeRunner().run(bad, workspace: ws.path, github: FakeGitHub(), githubWritesConfirmed: true, persistLog: false);
        expect(r.success, isFalse, reason: withArgs);
      }
    });

    test('release: asset must exist inside the project', () async {
      final gh = FakeGitHub();
      final w = wf('${header}permissions: { github: write }\njobs:\n  a:\n    steps:\n      - uses: fyleon/github-create-release@v1\n        with: { repo: o/r, tag: v1, asset: build/app.apk }\n');
      expect((await ForgeRunner().run(w, workspace: ws.path, github: gh, githubWritesConfirmed: true, persistLog: false)).success, isFalse);
      File('${ws.path}/build/app.apk')
        ..createSync(recursive: true)
        ..writeAsStringSync('apk');
      final rep = await ForgeRunner().run(w, workspace: ws.path, github: gh, githubWritesConfirmed: true, persistLog: false);
      expect(rep.success, isTrue);
      expect(gh.calls.last, 'release v1 draft=true'); // a draft unless the file says otherwise
      expect(gh.lastRelease, endsWith('build/app.apk'));
    });
  });

  group('the real bridge (mocked GitHub)', () {
    Future<GitHubForgeBridge> bridge(GitHubHttp http, {bool connected = true}) async {
      final vault = CredentialVault(MemorySecretStore());
      await vault.save(GitHubCredentials(accessToken: 'ghu_${'a' * 36}', refreshToken: 'ghr_${'a' * 36}', accessExpiresAt: DateTime.now().add(const Duration(hours: 6)), refreshExpiresAt: DateTime.now().add(const Duration(days: 100)), createdAt: DateTime.now()));
      return GitHubForgeBridge(GitHubApi(GitHubAuthManager(vault: vault, http: http, clientId: () async => 'CID'), http), isConnected: () => connected);
    }

    test('the bridge reports whether GitHub is connected', () async {
      expect((await bridge(_Router((m, p, q, b) => _err(500)), connected: false)).connected, isFalse);
      expect((await bridge(_Router((m, p, q, b) => _err(500)))).connected, isTrue);
    });

    test('dispatch finds the workflow by file name and returns the new run', () async {
      final fresh = DateTime.now().toUtc().add(const Duration(seconds: 2)).toIso8601String();
      final router = _Router((m, p, q, b) {
        if (p == '/repos/octo/site') return _ok({'id': 1, 'name': 'site', 'private': false, 'default_branch': 'main', 'owner': {'login': 'octo'}, 'permissions': {'push': true}});
        if (p.endsWith('/actions/workflows')) return _ok({'workflows': [{'id': 5, 'name': 'Android Build', 'path': '.github/workflows/android.yml', 'state': 'active'}]});
        if (m == 'POST') return _ok({}, 204);
        return _ok({'workflow_runs': [{'id': 77, 'name': 'Android Build', 'run_number': 3, 'status': 'queued', 'event': 'workflow_dispatch', 'head_branch': 'main', 'head_sha': 'x', 'created_at': fresh, 'html_url': 'https://github.com/octo/site/actions/runs/77', 'run_attempt': 1}]});
      });
      final out = await (await bridge(router)).dispatch(repo: 'octo/site', workflow: 'android.yml', ref: '', inputs: {'build_variant': 'debug'});
      expect(out['run_id'], '77');
      expect(router.bodies.any((b) => b is Map && b['ref'] == 'main'), isTrue);
    });

    test('an unknown workflow gives a message that lists the real ones', () async {
      final router = _Router((m, p, q, b) {
        if (p == '/repos/octo/site') return _ok({'id': 1, 'name': 'site', 'private': false, 'default_branch': 'main', 'owner': {'login': 'octo'}});
        return _ok({'workflows': [{'id': 5, 'name': 'CI', 'path': '.github/workflows/ci.yml', 'state': 'active'}]});
      });
      await expectLater((await bridge(router)).dispatch(repo: 'octo/site', workflow: 'nope.yml', ref: '', inputs: const {}), throwsA(predicate((e) => e is ForgeActionError && e.message.contains('ci.yml'))));
    });

    test('a repository the app cannot see gives the add-access hint', () async {
      final router = _Router((m, p, q, b) => _err(404));
      await expectLater((await bridge(router)).repoStatus(repo: 'octo/hidden'), throwsA(predicate((e) => e is ForgeActionError && e.message.contains('cannot see'))));
    });

    test('backup uploads only new / changed files and skips secrets', () async {
      File('${ws.path}/index.html').writeAsStringSync('<h1>x</h1>');
      File('${ws.path}/.env').writeAsStringSync('SECRET=1');
      var bkExists = false;
      final posted = <String>[];
      final router = _Router((m, p, q, b) {
        if (p == '/repos/octo/site') return _ok({'id': 1, 'name': 'site', 'private': true, 'default_branch': 'main', 'owner': {'login': 'octo'}, 'permissions': {'push': true}});
        if (m == 'GET' && p.endsWith('/git/ref/heads/main')) return _ok({'object': {'sha': 'H0'}});
        if (m == 'GET' && p.endsWith('/git/ref/heads/fyleon-backup/x')) return bkExists ? _ok({'object': {'sha': 'H0'}}) : _err(404);
        if (m == 'GET' && p.endsWith('/git/commits/H0')) return _ok({'tree': {'sha': 'T0'}});
        if (m == 'GET' && p.contains('/git/trees/T0')) return _ok({'truncated': false, 'tree': []});
        if (m == 'POST' && p.endsWith('/git/refs')) {
          bkExists = true;
          return _ok({'ref': 'x'}, 201);
        }
        if (m == 'POST' && p.endsWith('/git/blobs')) {
          posted.add('blob');
          return _ok({'sha': 'B1'}, 201);
        }
        if (m == 'POST' && p.endsWith('/git/trees')) return _ok({'sha': 'T1'}, 201);
        if (m == 'POST' && p.endsWith('/git/commits')) return _ok({'sha': 'C1abcdef'}, 201);
        if (m == 'PATCH') return _ok({'ref': 'x'});
        return _err(500, 'unexpected $m $p');
      });
      final lines = <String>[];
      final out = await (await bridge(router)).backup(repo: 'octo/site', branch: 'fyleon-backup/x', sourceAbs: ws.path, message: 'm', log: lines.add);
      expect(out['files'], '1');
      expect(posted.length, 1); // index.html only, never .env
      expect(lines.join('\n'), contains('1 new'));
    });
  });
}

// ---- small mocked GitHub for the bridge tests

class _Router implements GitHubHttp {
  _Router(this.handler);

  final HttpResult Function(String method, String path, Map<String, String> query, Object? body) handler;
  final List<Object?> bodies = [];

  @override
  Future<HttpBytes> download(Uri url, {Map<String, String> headers = const {}, int maxBytes = 5 * 1024 * 1024}) async => throw UnimplementedError();

  @override
  Future<HttpResult> upload(Uri url, List<int> bytes, {required String contentType, Map<String, String> headers = const {}}) async => throw UnimplementedError();

  @override
  Future<HttpResult> post(Uri url, Map<String, String> form) async => throw StateError('no refresh expected');

  @override
  Future<HttpResult> get(Uri url, {Map<String, String> headers = const {}}) async => handler('GET', Uri.decodeFull(url.path), url.queryParameters, null);

  @override
  Future<HttpResult> send(String method, Uri url, {Map<String, String> headers = const {}, Object? jsonBody}) async {
    bodies.add(jsonBody);
    return handler(method, Uri.decodeFull(url.path), url.queryParameters, jsonBody);
  }
}

HttpResult _ok(Object j, [int status = 200]) => j is List ? HttpResult(status, const {}, const {}, list: j) : HttpResult(status, Map<String, dynamic>.from(j as Map), const {});
HttpResult _err(int s, [String m = 'nope']) => HttpResult(s, {'message': m}, const {});

