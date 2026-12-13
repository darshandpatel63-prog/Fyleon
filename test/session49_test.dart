import 'package:flutter_test/flutter_test.dart';
import 'package:fyleon/core/security/secret_store.dart';
import 'package:fyleon/features/codestudio/github/github_api.dart';
import 'package:fyleon/features/codestudio/github/github_auth_manager.dart';
import 'package:fyleon/features/codestudio/github/github_collab.dart';
import 'package:fyleon/features/codestudio/github/github_credentials.dart';
import 'package:fyleon/features/codestudio/github/github_danger.dart';
import 'package:fyleon/features/codestudio/github/github_http.dart';
import 'package:fyleon/features/codestudio/github/github_repos.dart';

class Router implements GitHubHttp {
  Router(this.handler);

  final HttpResult Function(String method, String path, Map<String, String> query, Object? body) handler;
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
  Future<HttpBytes> download(Uri url, {Map<String, String> headers = const {}, int maxBytes = 5 * 1024 * 1024}) async => throw UnimplementedError();

  @override
  Future<HttpResult> post(Uri url, Map<String, String> form) async => throw StateError('no refresh expected');

  @override
  Future<HttpResult> get(Uri url, {Map<String, String> headers = const {}}) async => _run('GET', url, null);

  @override
  Future<HttpResult> send(String method, Uri url, {Map<String, String> headers = const {}, Object? jsonBody}) async => _run(method, url, jsonBody);
}

HttpResult ok(Object j, [int status = 200]) => j is List ? HttpResult(status, const {}, const {}, list: j) : HttpResult(status, Map<String, dynamic>.from(j as Map), const {});
HttpResult err(int s, [String m = 'nope']) => HttpResult(s, {'message': m}, const {});

Future<GitHubCollab> collab(Router r) async {
  final vault = CredentialVault(MemorySecretStore());
  await vault.save(GitHubCredentials(accessToken: 'ghu_${'a' * 36}', refreshToken: 'ghr_${'a' * 36}', accessExpiresAt: DateTime.now().add(const Duration(hours: 6)), refreshExpiresAt: DateTime.now().add(const Duration(days: 100)), createdAt: DateTime.now()));
  return GitHubCollab(GitHubApi(GitHubAuthManager(vault: vault, http: r, clientId: () async => 'CID'), r));
}

const repo = GitHubRepo(id: 1, owner: 'octo', name: 'site', isPrivate: true, defaultBranch: 'main', description: '', htmlUrl: '');

Map<String, dynamic> issueJson(int n, String title, {bool pr = false, String created = '2020-01-01T00:00:00Z', List<Object> labels = const []}) =>
    {'number': n, 'title': title, 'body': 'b', 'state': 'open', 'user': {'login': 'octo'}, 'labels': labels, 'comments': 2, 'created_at': created, 'html_url': 'https://github.com/octo/site/issues/$n', if (pr) 'pull_request': {}};

Map<String, dynamic> prJson(int n, {bool merged = false, String sha = 'HEAD1', String? mergeableState = 'clean'}) => {
      'number': n,
      'title': 'Add thing',
      'body': 'desc',
      'state': merged ? 'closed' : 'open',
      'draft': false,
      'merged': merged,
      'mergeable': true,
      'mergeable_state': mergeableState,
      'head': {'ref': 'feature', 'sha': sha},
      'base': {'ref': 'main'},
      'user': {'login': 'octo'},
      'html_url': 'https://github.com/octo/site/pull/$n',
      'changed_files': 3,
      'additions': 10,
      'deletions': 2,
      'created_at': '2026-12-10T10:00:00Z',
    };

String freshIso() => DateTime.now().toUtc().add(const Duration(seconds: 2)).toIso8601String();

void main() {
  group('pure helpers', () {
    test('patch lines get colours and numbers', () {
      const patch = '@@ -10,3 +10,4 @@ class A {\n context one\n-old line\n+new line\n+another\n context two\n\\ No newline at end of file';
      final l = parseUnifiedPatch(patch);
      expect(l.map((e) => e.kind), [PatchKind.hunk, PatchKind.context, PatchKind.remove, PatchKind.add, PatchKind.add, PatchKind.context, PatchKind.meta]);
      expect(l[1].oldNo, 10);
      expect(l[1].newNo, 10);
      expect(l[2].oldNo, 11);
      expect(l[3].newNo, 11);
      expect(l[4].newNo, 12);
      expect(l[5].newNo, 13);
      expect(l[3].text, 'new line');
      expect(parseUnifiedPatch(''), isEmpty);
    });

    test('checks summary', () {
      expect(summarizeChecks(const [], null).state, ChecksState.none);
      expect(summarizeChecks([(name: 'a', status: 'completed', conclusion: 'success')], null).state, ChecksState.passing);
      expect(summarizeChecks([(name: 'a', status: 'completed', conclusion: 'success'), (name: 'b', status: 'in_progress', conclusion: null)], null).state, ChecksState.pending);
      expect(summarizeChecks([(name: 'a', status: 'completed', conclusion: 'failure'), (name: 'b', status: 'in_progress', conclusion: null)], null).state, ChecksState.failing);
      expect(summarizeChecks(const [], 'failure').state, ChecksState.failing);
      expect(summarizeChecks(const [], 'pending').state, ChecksState.pending);
      expect(summarizeChecks(const [], 'success').state, ChecksState.passing);
      expect(summarizeChecks([(name: 'a', status: 'completed', conclusion: 'success')], null).lines, ['a: success']);
    });
  });

  group('issues', () {
    test('list removes pull requests and reads labels', () async {
      final r = Router((m, p, q, b) => ok([issueJson(1, 'Bug', labels: [{'name': 'bug'}]), issueJson(2, 'A PR', pr: true)]));
      final l = await (await collab(r)).issues(repo);
      expect(l.map((i) => i.title), ['Bug']);
      expect(l.single.labels, ['bug']);
      expect(r.queries.single['state'], 'open');
    });

    test('create sends title, body and labels', () async {
      final r = Router((m, p, q, b) => ok(issueJson(5, 'New'), 201));
      final i = await (await collab(r)).createIssue(repo, title: 'New', body: 'text', labels: ['bug']);
      expect(i.number, 5);
      expect(r.log.single, 'POST /repos/octo/site/issues');
      expect(r.bodies.single, {'title': 'New', 'body': 'text', 'labels': ['bug']});
    });

    test('lost answer: the issue is found, not created a second time', () async {
      var posts = 0;
      final r = Router((m, p, q, b) {
        if (m == 'POST') {
          posts++;
          throw const GitHubNetworkException();
        }
        return ok([issueJson(9, 'Same title', created: freshIso())]);
      });
      final i = await (await collab(r)).createIssue(repo, title: 'Same title');
      expect(i.number, 9);
      expect(posts, 1);
    });

    test('lost answer and nothing new on GitHub: reported, not repeated', () async {
      var posts = 0;
      final r = Router((m, p, q, b) {
        if (m == 'POST') {
          posts++;
          throw const GitHubNetworkException();
        }
        return ok([issueJson(9, 'Same title', created: '2020-01-01T00:00:00Z')]);
      });
      await expectLater((await collab(r)).createIssue(repo, title: 'Same title'), throwsA(isA<OutcomeUnknown>()));
      expect(posts, 1);
    });

    test('close and reopen are plain state changes', () async {
      final r = Router((m, p, q, b) => ok({}));
      final c = await collab(r);
      await c.updateIssue(repo, 4, state: 'closed');
      await c.updateIssue(repo, 4, state: 'open', title: 'T');
      expect(r.log, ['PATCH /repos/octo/site/issues/4', 'PATCH /repos/octo/site/issues/4']);
      expect(r.bodies, [{'state': 'closed'}, {'state': 'open', 'title': 'T'}]);
    });

    test('comment: lost answer is checked first', () async {
      var posts = 0;
      final r = Router((m, p, q, b) {
        if (m == 'POST') {
          posts++;
          throw const GitHubNetworkException();
        }
        return ok([{'id': 1, 'user': {'login': 'octo'}, 'body': 'Thanks!', 'created_at': freshIso()}]);
      });
      await (await collab(r)).addComment(repo, 3, 'Thanks!');
      expect(posts, 1);
    });

    test('labels', () async {
      final r = Router((m, p, q, b) => ok([{'name': 'bug'}, {'name': 'docs'}]));
      expect(await (await collab(r)).labels(repo), ['bug', 'docs']);
    });
  });

  group('pull requests', () {
    test('create sends head, base, draft; lost answer returns the existing one', () async {
      final r = Router((m, p, q, b) => ok(prJson(7), 201));
      final c = await collab(r);
      final pr = await c.createPull(repo, title: 'Add thing', head: 'feature', base: 'main', body: 'desc', draft: true);
      expect(pr.number, 7);
      expect(r.bodies.single, {'title': 'Add thing', 'head': 'feature', 'base': 'main', 'body': 'desc', 'draft': true});

      var posts = 0;
      final lost = Router((m, p, q, b) {
        if (m == 'POST') {
          posts++;
          throw const GitHubNetworkException();
        }
        return ok([prJson(8)]);
      });
      final found = await (await collab(lost)).createPull(repo, title: 'Add thing', head: 'feature', base: 'main');
      expect(found.number, 8);
      expect(posts, 1);
      expect(lost.queries.last, {'head': 'octo:feature', 'base': 'main', 'state': 'all'});
    });

    test('details: conflicts and counts', () async {
      final r = Router((m, p, q, b) => ok(prJson(7, mergeableState: 'dirty')));
      final pr = await (await collab(r)).pull(repo, 7);
      expect(pr.hasConflicts, isTrue);
      expect(pr.changedFiles, 3);
      expect(pr.headSha, 'HEAD1');
      expect(pr.open, isTrue);
    });

    test('compare tells whether there is anything to merge', () async {
      final r = Router((m, p, q, b) => ok({'ahead_by': 2, 'behind_by': 1, 'files': [{}, {}, {}]}));
      final c = await (await collab(r)).compare(repo, 'main', 'feature/x');
      expect(c.aheadBy, 2);
      expect(c.files, 3);
      expect(r.log.single, 'GET /repos/octo/site/compare/main...feature%2Fx');
    });

    test('files with patches and reviews', () async {
      final r = Router((m, p, q, b) {
        if (p.endsWith('/files')) return ok([{'filename': 'a.dart', 'status': 'modified', 'additions': 3, 'deletions': 1, 'patch': '@@ -1 +1 @@\n-a\n+b'}]);
        return ok([{'user': {'login': 'rev'}, 'state': 'APPROVED', 'body': 'ok'}]);
      });
      final c = await collab(r);
      expect((await c.files(repo, 7)).single.additions, 3);
      expect((await c.reviews(repo, 7)).single.state, 'APPROVED');
    });

    test('review event and reviewers', () async {
      final r = Router((m, p, q, b) => ok({}));
      final c = await collab(r);
      await c.submitReview(repo, 7, 'REQUEST_CHANGES', 'please fix');
      await c.requestReviewers(repo, 7, ['alice']);
      expect(r.bodies, [{'event': 'REQUEST_CHANGES', 'body': 'please fix'}, {'reviewers': ['alice']}]);
    });

    test('merge needs the typed repository name; sends method and head sha', () async {
      final r = Router((m, p, q, b) => ok({'merged': true}));
      final c = await collab(r);
      final pr = PullInfo.fromJson(prJson(7))!;
      await expectLater(c.merge(repo, pr, method: 'squash', confirm: const DangerConfirmation('wrong')), throwsA(isA<ConfirmationRequired>()));
      expect(r.log, isEmpty);
      await c.merge(repo, pr, method: 'squash', confirm: const DangerConfirmation('octo/site'));
      expect(r.log.single, 'PUT /repos/octo/site/pulls/7/merge');
      expect(r.bodies.single, {'merge_method': 'squash', 'sha': 'HEAD1'});
    });

    test('someone pushed meanwhile (409) -> nothing merged, clear message', () async {
      final r = Router((m, p, q, b) => err(409, 'Head branch was modified'));
      await expectLater((await collab(r)).merge(repo, PullInfo.fromJson(prJson(7))!, method: 'merge', confirm: const DangerConfirmation('octo/site')), throwsA(isA<RemoteChanged>()));
    });

    test('merge: lost answer is checked; merged = success, not merged = reported, never sent twice', () async {
      var puts = 0;
      final merged = Router((m, p, q, b) {
        if (m == 'PUT') {
          puts++;
          throw const GitHubNetworkException();
        }
        return ok(prJson(7, merged: true));
      });
      await (await collab(merged)).merge(repo, PullInfo.fromJson(prJson(7))!, method: 'merge', confirm: const DangerConfirmation('octo/site'));
      expect(puts, 1);
      final notMerged = Router((m, p, q, b) {
        if (m == 'PUT') throw const GitHubNetworkException();
        return ok(prJson(7));
      });
      await expectLater((await collab(notMerged)).merge(repo, PullInfo.fromJson(prJson(7))!, method: 'merge', confirm: const DangerConfirmation('octo/site')), throwsA(isA<OutcomeUnknown>()));
    });

    test('checks: runs + status, and a missing status permission does not break it', () async {
      final r = Router((m, p, q, b) {
        if (p.endsWith('/check-runs')) return ok({'check_runs': [{'name': 'build', 'status': 'completed', 'conclusion': 'success'}]});
        return HttpResult(403, {'message': 'Resource not accessible by integration'}, {'x-accepted-github-permissions': 'statuses=read'});
      });
      final s = await (await collab(r)).checks(repo, 'HEAD1');
      expect(s.state, ChecksState.passing);
    });

    test('close a pull request', () async {
      final r = Router((m, p, q, b) => ok({}));
      await (await collab(r)).updatePull(repo, 7, state: 'closed');
      expect(r.log.single, 'PATCH /repos/octo/site/pulls/7');
      expect(r.bodies.single, {'state': 'closed'});
    });
  });
}
