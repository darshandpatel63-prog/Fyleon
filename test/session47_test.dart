import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:fyleon/core/security/secret_store.dart';
import 'package:fyleon/features/codestudio/github/github_api.dart';
import 'package:fyleon/features/codestudio/github/github_auth_manager.dart';
import 'package:fyleon/features/codestudio/github/github_backup_plan.dart';
import 'package:fyleon/features/codestudio/github/github_credentials.dart';
import 'package:fyleon/features/codestudio/github/github_danger.dart';
import 'package:fyleon/features/codestudio/github/github_http.dart';
import 'package:fyleon/features/codestudio/github/github_repos.dart';

Uint8List b(String s) => Uint8List.fromList(utf8.encode(s));

/// A pretend GitHub: [handler] gets the call and returns a result (or throws).
class Router implements GitHubHttp {
  Router(this.handler);

  final HttpResult Function(String method, String path, Map<String, String> query, Object? body) handler;
  final List<String> log = [];
  final List<Object?> bodies = [];

  HttpResult _run(String m, Uri u, Object? body) {
    log.add('$m ${u.path}');
    bodies.add(body);
    return handler(m, Uri.decodeFull(u.path), u.queryParameters, body);
  }

  @override
  Future<HttpResult> upload(Uri url, List<int> bytes, {required String contentType, Map<String, String> headers = const {}}) async => throw UnimplementedError();

  @override
  Future<HttpBytes> download(Uri url, {Map<String, String> headers = const {}, int maxBytes = 5 * 1024 * 1024}) async => throw UnimplementedError();

  @override
  Future<HttpResult> post(Uri url, Map<String, String> form) async => throw StateError('refresh must not be needed here');

  @override
  Future<HttpResult> get(Uri url, {Map<String, String> headers = const {}}) async => _run('GET', url, null);

  @override
  Future<HttpResult> send(String method, Uri url, {Map<String, String> headers = const {}, Object? jsonBody}) async => _run(method, url, jsonBody);
}

HttpResult ok(Object j, [int status = 200]) => j is List ? HttpResult(status, const {}, const {}, list: j) : HttpResult(status, Map<String, dynamic>.from(j as Map), const {});
HttpResult err(int s, [String m = 'nope']) => HttpResult(s, {'message': m}, const {});

Future<GitHubRepos> repos(Router r) async {
  final store = MemorySecretStore();
  final vault = CredentialVault(store);
  await vault.save(GitHubCredentials(accessToken: 'ghu_${'a' * 36}', refreshToken: 'ghr_${'a' * 36}', accessExpiresAt: DateTime.now().add(const Duration(hours: 6)), refreshExpiresAt: DateTime.now().add(const Duration(days: 100)), createdAt: DateTime.now()));
  final m = GitHubAuthManager(vault: vault, http: r, clientId: () async => 'CID');
  return GitHubRepos(GitHubApi(m, r));
}

const repo = GitHubRepo(id: 1, owner: 'octo', name: 'site', isPrivate: true, defaultBranch: 'main', description: '', htmlUrl: '');

Map<String, dynamic> repoJson(int id, String name) => {'id': id, 'name': name, 'private': false, 'default_branch': 'main', 'owner': {'login': 'octo'}, 'html_url': 'https://github.com/octo/$name'};

void main() {
  group('backup planning (pure)', () {
    test('git blob sha matches git', () {
      expect(gitBlobSha(const []), 'e69de29bb2d1d6434b8b29ae775ad8c2e48c5391');
      expect(gitBlobSha(b('hello\n')), 'ce013625030ba8dba906f756967f9e9ca394464a');
    });

    test('secrets and generated folders never go up', () {
      expect(backupExclusionReason('.env', 1), isNotNull);
      expect(backupExclusionReason('config/.env.production', 1), isNotNull);
      expect(backupExclusionReason('android/upload.jks', 1), isNotNull);
      expect(backupExclusionReason('keys/server.pem', 1), isNotNull);
      expect(backupExclusionReason('android/key.properties', 1), isNotNull);
      expect(backupExclusionReason('.fyleon/forge/config/secrets.yml', 1), isNotNull);
      expect(backupExclusionReason('node_modules/x/index.js', 1), isNotNull);
      expect(backupExclusionReason('build/app.apk', 1), isNotNull);
      expect(backupExclusionReason('big.bin', 26 * 1024 * 1024), isNotNull);
      expect(backupExclusionReason('lib/main.dart', 100), isNull);
      expect(backupExclusionReason('docs/env.md', 100), isNull);
    });

    test('added / modified / unchanged / remote-only / skipped', () {
      final local = {
        'a.txt': b('same'),
        'b.txt': b('changed locally'),
        'c.txt': b('new'),
        '.env': b('SECRET=1'),
      };
      final remote = [RemoteBlob('a.txt', gitBlobSha(b('same'))), RemoteBlob('b.txt', gitBlobSha(b('old'))), RemoteBlob('gone.txt', 'abc')];
      final p = planBackup(local, remote);
      expect(p.added, ['c.txt']);
      expect(p.modified, ['b.txt']);
      expect(p.unchanged, ['a.txt']);
      expect(p.remoteOnly, ['gone.txt']); // left alone: a backup never deletes
      expect(p.skipped.single.path, '.env');
      expect(p.changes, ['c.txt', 'b.txt']);
      expect(p.nothingToDo, isFalse);
    });

    test('nothing to do when everything is the same', () {
      final p = planBackup({'a.txt': b('x')}, [RemoteBlob('a.txt', gitBlobSha(b('x')))]);
      expect(p.nothingToDo, isTrue);
    });

    test('too many changed files is refused with a clear message', () {
      final many = {for (var i = 0; i < 301; i++) 'f$i.txt': b('$i')};
      expect(() => planBackup(many, const []), throwsA(isA<BackupPlanError>()));
    });

    test('backup branch name', () {
      expect(backupBranchName('My Site 2'), 'fyleon-backup/my-site-2');
      expect(backupBranchName('***'), 'fyleon-backup/project');
    });
  });

  group('danger rules for git refs', () {
    test('normal commit update is safe, force update needs typed confirmation', () {
      expect(classifyOperation('PATCH', '/repos/o/r/git/refs/heads/x', {'sha': 'a', 'force': false}), DangerLevel.safe);
      expect(classifyOperation('PATCH', '/repos/o/r/git/refs/heads/x', {'sha': 'a', 'force': true}), DangerLevel.confirm);
    });
  });

  group('addresses are encoded exactly once', () {
    test('a branch with a slash and a file with a space', () async {
      final seen = <String>[];
      final router = Router((m, path, q, body) {
        seen.add(path);
        return ok({'object': {'sha': 'H'}, 'type': 'file', 'encoding': 'base64', 'content': base64Encode(b('x')), 'sha': 'S', 'size': 1});
      });
      final svc = await repos(router);
      await svc.branchHead(repo, 'fyleon-backup/my site');
      await svc.readFile(repo, 'a b/c#d.txt', 'main');
      expect(seen[0], '/repos/octo/site/git/ref/heads/fyleon-backup/my site');
      expect(seen[1], '/repos/octo/site/contents/a b/c#d.txt');
    });
  });

  group('repositories', () {
    test('list reads every installation page and removes duplicates', () async {
      final page1 = [for (var i = 0; i < 100; i++) repoJson(i + 1, 'r${i + 1}')];
      final router = Router((m, path, q, body) {
        if (path == '/user/installations/10/repositories') return q['page'] == '1' ? ok({'repositories': page1}) : ok({'repositories': [repoJson(500, 'last')]});
        if (path == '/user/installations/11/repositories') return ok({'repositories': [repoJson(1, 'r1'), repoJson(900, 'org-one')]});
        return err(404);
      });
      final inst = [
        const GitHubInstallation(id: 10, account: 'octo', accountType: 'User', allRepositories: false, permissions: {}),
        const GitHubInstallation(id: 11, account: 'acme', accountType: 'Organization', allRepositories: true, permissions: {}),
      ];
      final list = await (await repos(router)).list(inst);
      expect(list.length, 102);
      expect(list.where((r) => r.id == 1).length, 1);
      expect(list.first.installationId, isNotNull);
    });

    test('create sends a safe body; bad names never reach GitHub', () async {
      final router = Router((m, path, q, body) => ok(repoJson(7, 'newone'), 201));
      final svc = await repos(router);
      final r = await svc.create(name: 'newone', owner: 'octo', description: 'd', isPrivate: true);
      expect(r.fullName, 'octo/newone');
      expect(router.log.single, 'POST /user/repos');
      expect(router.bodies.single, {'name': 'newone', 'description': 'd', 'private': true, 'auto_init': true});
      await expectLater(svc.create(name: 'bad name!', owner: 'octo'), throwsA(isA<GitHubApiException>()));
      expect(router.log.length, 1);
    });

    test('organization repositories use the organization endpoint', () async {
      final router = Router((m, path, q, body) => ok(repoJson(8, 'orgrepo'), 201));
      await (await repos(router)).create(name: 'orgrepo', owner: 'octo', org: 'acme');
      expect(router.log.single, 'POST /orgs/acme/repos');
    });

    test('lost connection while creating: checks first, never creates a second repository', () async {
      var posts = 0;
      final router = Router((m, path, q, body) {
        if (m == 'POST') {
          posts++;
          throw const GitHubNetworkException();
        }
        return ok(repoJson(9, 'maybe')); // GET shows it exists
      });
      final r = await (await repos(router)).create(name: 'maybe', owner: 'octo');
      expect(r.name, 'maybe');
      expect(posts, 1);
    });

    test('lost connection and the repository does not exist: the problem is reported, not retried', () async {
      final router = Router((m, path, q, body) {
        if (m == 'POST') throw const GitHubNetworkException();
        return err(404);
      });
      await expectLater((await repos(router)).create(name: 'x', owner: 'octo'), throwsA(isA<OutcomeUnknown>()));
    });

    test('a repository the app cannot see gives the add-access hint', () async {
      final router = Router((m, path, q, body) => err(404));
      await expectLater((await repos(router)).requireAccess('octo', 'hidden'), throwsA(isA<RepoNotAccessible>()));
    });
  });

  group('files', () {
    test('folder listing: folders first', () async {
      final router = Router((m, path, q, body) => ok([
            {'name': 'b.txt', 'path': 'b.txt', 'type': 'file', 'size': 3, 'sha': 's1'},
            {'name': 'src', 'path': 'src', 'type': 'dir', 'size': 0, 'sha': 's2'},
            {'name': 'A.md', 'path': 'A.md', 'type': 'file', 'size': 3, 'sha': 's3'},
          ]));
      final l = await (await repos(router)).listFolder(repo, '', 'main');
      expect(l.map((e) => e.name), ['src', 'A.md', 'b.txt']);
    });

    test('read decodes base64 with line breaks', () async {
      final text = 'hello world ' * 20;
      final enc = base64Encode(utf8.encode(text));
      final withBreaks = '${enc.substring(0, 60)}\n${enc.substring(60)}\n';
      final router = Router((m, path, q, body) => ok({'type': 'file', 'encoding': 'base64', 'content': withBreaks, 'sha': 'abc', 'size': text.length}));
      final f = await (await repos(router)).readFile(repo, 'dir/my file.txt', 'main');
      expect(utf8.decode(f.bytes), text);
      expect(f.sha, 'abc');
      expect(router.log.single, 'GET /repos/octo/site/contents/dir/my%20file.txt'); // encoded exactly once, as GitHub expects
    });

    test('write sends base64, branch and the sha it read', () async {
      final router = Router((m, path, q, body) => ok({'commit': {'sha': 'C1'}}));
      final c = await (await repos(router)).writeFile(repo, 'a.txt', b('hi'), branch: 'main', message: 'Update a.txt', sha: 'OLD');
      expect(c, 'C1');
      expect(router.bodies.single, {'message': 'Update a.txt', 'content': base64Encode(b('hi')), 'branch': 'main', 'sha': 'OLD'});
    });

    test('file changed on GitHub meanwhile -> RemoteChanged, nothing overwritten', () async {
      final router = Router((m, path, q, body) => err(409, 'sha does not match'));
      await expectLater((await repos(router)).writeFile(repo, 'a.txt', b('hi'), branch: 'main', message: 'm', sha: 'OLD'), throwsA(isA<RemoteChanged>()));
    });

    test('lost connection while writing: if the content is already there it counts as done, else it is reported', () async {
      final applied = Router((m, path, q, body) {
        if (m == 'PUT') throw const GitHubNetworkException();
        return ok({'type': 'file', 'encoding': 'base64', 'content': base64Encode(b('hi')), 'sha': gitBlobSha(b('hi')), 'size': 2});
      });
      expect(await (await repos(applied)).writeFile(repo, 'a.txt', b('hi'), branch: 'main', message: 'm'), '');
      final notApplied = Router((m, path, q, body) {
        if (m == 'PUT') throw const GitHubNetworkException();
        return ok({'type': 'file', 'encoding': 'base64', 'content': base64Encode(b('old')), 'sha': gitBlobSha(b('old')), 'size': 3});
      });
      await expectLater((await repos(notApplied)).writeFile(repo, 'a.txt', b('hi'), branch: 'main', message: 'm', sha: gitBlobSha(b('old'))), throwsA(isA<OutcomeUnknown>()));
      expect(notApplied.log.where((l) => l.startsWith('PUT')).length, 1);
    });
  });

  group('branches', () {
    test('ensureBranch creates a missing branch from the default and is a no-op when it exists', () async {
      final created = <String>[];
      final router = Router((m, path, q, body) {
        if (m == 'GET' && path.endsWith('/git/ref/heads/main')) return ok({'object': {'sha': 'H0'}});
        if (m == 'GET' && path.endsWith('/git/ref/heads/fyleon-backup/site')) return created.isEmpty ? err(404) : ok({'object': {'sha': 'H0'}});
        if (m == 'POST' && path.endsWith('/git/refs')) {
          created.add((body as Map)['ref'] as String);
          return ok({'ref': 'x'}, 201);
        }
        return err(500);
      });
      final svc = await repos(router);
      expect(await svc.ensureBranch(repo, 'fyleon-backup/site', from: 'main'), 'H0');
      expect(created, ['refs/heads/fyleon-backup/site']);
      expect(await svc.ensureBranch(repo, 'fyleon-backup/site', from: 'main'), 'H0');
      expect(created.length, 1);
    });

    test('empty repository gives a plain message', () async {
      final router = Router((m, path, q, body) => err(409, 'Git Repository is empty.'));
      await expectLater((await repos(router)).branchHead(repo, 'main'), throwsA(predicate((e) => e is GitHubApiException && e.message.contains('empty'))));
    });
  });

  group('one-commit upload (backup)', () {
    Router happy({HttpResult Function()? onRef}) => Router((m, path, q, body) {
          if (m == 'GET' && path.endsWith('/git/ref/heads/bk')) return ok({'object': {'sha': 'H1'}});
          if (m == 'GET' && path.endsWith('/git/commits/H1')) return ok({'tree': {'sha': 'T0'}});
          if (m == 'POST' && path.endsWith('/git/blobs')) return ok({'sha': 'B${(body as Map)['content'].toString().length}'}, 201);
          if (m == 'POST' && path.endsWith('/git/trees')) return ok({'sha': 'T1'}, 201);
          if (m == 'POST' && path.endsWith('/git/commits')) return ok({'sha': 'C1'}, 201);
          if (m == 'PATCH' && path.endsWith('/git/refs/heads/bk')) return onRef != null ? onRef() : ok({'ref': 'x'});
          return err(500, 'unexpected $m $path');
        });

    test('blobs -> tree on the old tree -> commit on the old head -> NON-forced ref update', () async {
      final router = happy();
      final steps = <int>[];
      final sha = await (await repos(router)).commitFiles(repo, branch: 'bk', createFrom: 'main', files: {'a.txt': b('A'), 'dir/b.txt': b('BB')}, message: 'Backup', onProgress: (d, t) => steps.add(d));
      expect(sha, 'C1');
      expect(router.log.where((l) => l.startsWith('POST') && l.endsWith('/git/blobs')).length, 2);
      final treeBody = router.bodies[router.log.indexWhere((l) => l.endsWith('/git/trees'))] as Map;
      expect(treeBody['base_tree'], 'T0');
      expect((treeBody['tree'] as List).map((e) => (e as Map)['path']), ['a.txt', 'dir/b.txt']);
      final commitBody = router.bodies[router.log.indexWhere((l) => l.endsWith('/git/commits') && l.startsWith('POST'))] as Map;
      expect(commitBody['parents'], ['H1']);
      expect(router.bodies.last, {'sha': 'C1', 'force': false});
      expect(steps.last, 5);
    });

    test('branch moved by someone else -> RemoteChanged (nothing forced)', () async {
      final router = happy(onRef: () => err(422, 'Update is not a fast forward'));
      await expectLater((await repos(router)).commitFiles(repo, branch: 'bk', createFrom: 'main', files: {'a.txt': b('A')}, message: 'm'), throwsA(isA<RemoteChanged>()));
    });

    test('lost connection on the final step: success only if the branch really moved', () async {
      var head = 'H1';
      final router = Router((m, path, q, body) {
        if (m == 'GET' && path.endsWith('/git/ref/heads/bk')) return ok({'object': {'sha': head}});
        if (m == 'GET' && path.endsWith('/git/commits/H1')) return ok({'tree': {'sha': 'T0'}});
        if (m == 'POST' && path.endsWith('/git/blobs')) return ok({'sha': 'B1'}, 201);
        if (m == 'POST' && path.endsWith('/git/trees')) return ok({'sha': 'T1'}, 201);
        if (m == 'POST' && path.endsWith('/git/commits')) return ok({'sha': 'C1'}, 201);
        if (m == 'PATCH') {
          head = 'C1'; // GitHub applied it, but the answer got lost
          throw const GitHubNetworkException();
        }
        return err(500);
      });
      expect(await (await repos(router)).commitFiles(repo, branch: 'bk', createFrom: 'main', files: {'a.txt': b('A')}, message: 'm'), 'C1');
      expect(router.log.where((l) => l.startsWith('PATCH')).length, 1); // never sent twice
    });

    test('lost connection and the branch did NOT move: reported, not repeated', () async {
      final router = Router((m, path, q, body) {
        if (m == 'GET' && path.endsWith('/git/ref/heads/bk')) return ok({'object': {'sha': 'H1'}});
        if (m == 'GET' && path.endsWith('/git/commits/H1')) return ok({'tree': {'sha': 'T0'}});
        if (m == 'POST') return ok({'sha': 'X1'}, 201);
        if (m == 'PATCH') throw const GitHubNetworkException();
        return err(500);
      });
      await expectLater((await repos(router)).commitFiles(repo, branch: 'bk', createFrom: 'main', files: {'a.txt': b('A')}, message: 'm'), throwsA(isA<OutcomeUnknown>()));
      expect(router.log.where((l) => l.startsWith('PATCH')).length, 1);
    });

    test('nothing to upload is refused', () async {
      await expectLater((await repos(happy())).commitFiles(repo, branch: 'bk', createFrom: 'main', files: {}, message: 'm'), throwsA(isA<GitHubApiException>()));
    });
  });

  group('remote tree and download', () {
    test('tree lists files only; truncated trees are refused', () async {
      final router = Router((m, path, q, body) {
        if (path.endsWith('/git/ref/heads/main')) return ok({'object': {'sha': 'H'}});
        if (path.endsWith('/git/commits/H')) return ok({'tree': {'sha': 'T'}});
        return ok({'truncated': false, 'tree': [{'path': 'a', 'type': 'blob', 'sha': 's1'}, {'path': 'd', 'type': 'tree', 'sha': 's2'}, {'path': 'd/b', 'type': 'blob', 'sha': 's3'}]});
      });
      final t = await (await repos(router)).remoteTree(repo, 'main');
      expect(t.map((e) => e.path), ['a', 'd/b']);
      final big = Router((m, path, q, body) {
        if (path.endsWith('/git/ref/heads/main')) return ok({'object': {'sha': 'H'}});
        if (path.endsWith('/git/commits/H')) return ok({'tree': {'sha': 'T'}});
        return ok({'truncated': true, 'tree': []});
      });
      await expectLater((await repos(big)).remoteTree(repo, 'main'), throwsA(isA<GitHubApiException>()));
    });

    test('download reads every blob', () async {
      final router = Router((m, path, q, body) {
        if (path.endsWith('/git/ref/heads/main')) return ok({'object': {'sha': 'H'}});
        if (path.endsWith('/git/commits/H')) return ok({'tree': {'sha': 'T'}});
        if (path.contains('/git/trees/')) return ok({'truncated': false, 'tree': [{'path': 'a.txt', 'type': 'blob', 'sha': 's1'}, {'path': 'd/b.txt', 'type': 'blob', 'sha': 's2'}]});
        if (path.endsWith('/git/blobs/s1')) return ok({'content': base64Encode(b('AAA')), 'encoding': 'base64'});
        return ok({'content': base64Encode(b('BBB')), 'encoding': 'base64'});
      });
      final files = await (await repos(router)).downloadAll(repo, 'main');
      expect(utf8.decode(files['d/b.txt']!), 'BBB');
      expect(files.length, 2);
    });
  });
}
