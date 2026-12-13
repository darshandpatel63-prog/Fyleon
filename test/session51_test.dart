import 'package:flutter_test/flutter_test.dart';
import 'package:fyleon/core/security/secret_store.dart';
import 'package:fyleon/features/codestudio/github/github_api.dart';
import 'package:fyleon/features/codestudio/github/github_auth_manager.dart';
import 'package:fyleon/features/codestudio/github/github_credentials.dart';
import 'package:fyleon/features/codestudio/github/github_danger.dart';
import 'package:fyleon/features/codestudio/github/github_http.dart';
import 'package:fyleon/features/codestudio/github/github_releases.dart';
import 'package:fyleon/features/codestudio/github/github_repos.dart';

class Uploaded {
  Uploaded(this.url, this.bytes, this.contentType);

  final Uri url;
  final List<int> bytes;
  final String contentType;
}

class Router implements GitHubHttp {
  Router(this.handler, {this.onUpload, this.onDownload});

  final HttpResult Function(String method, String path, Map<String, String> query, Object? body) handler;
  final HttpResult Function(Uri url, List<int> bytes)? onUpload;
  final HttpBytes Function(Uri url, Map<String, String> headers)? onDownload;
  final List<String> log = [];
  final List<Uploaded> uploads = [];
  final List<Map<String, String>> downloadHeaders = [];

  @override
  Future<HttpResult> upload(Uri url, List<int> bytes, {required String contentType, Map<String, String> headers = const {}}) async {
    log.add('UPLOAD ${url.host}${url.path}');
    uploads.add(Uploaded(url, bytes, contentType));
    return onUpload!(url, bytes);
  }

  @override
  Future<HttpBytes> download(Uri url, {Map<String, String> headers = const {}, int maxBytes = 5 * 1024 * 1024}) async {
    log.add('DOWNLOAD ${url.path}');
    downloadHeaders.add(headers);
    return onDownload!(url, headers);
  }

  @override
  Future<HttpResult> post(Uri url, Map<String, String> form) async => throw StateError('no refresh expected');

  @override
  Future<HttpResult> get(Uri url, {Map<String, String> headers = const {}}) async {
    log.add('GET ${url.path}');
    return handler('GET', url.path, url.queryParameters, null);
  }

  @override
  Future<HttpResult> send(String method, Uri url, {Map<String, String> headers = const {}, Object? jsonBody}) async {
    log.add('$method ${url.path}');
    return handler(method, url.path, url.queryParameters, jsonBody);
  }
}

HttpResult ok(Object j, [int status = 200]) => j is List ? HttpResult(status, const {}, const {}, list: j) : HttpResult(status, Map<String, dynamic>.from(j as Map), const {});
HttpResult err(int s, [String m = 'nope']) => HttpResult(s, {'message': m}, const {});

Future<GitHubReleases> svc(Router r) async {
  final vault = CredentialVault(MemorySecretStore());
  await vault.save(GitHubCredentials(accessToken: 'ghu_${'a' * 36}', refreshToken: 'ghr_${'a' * 36}', accessExpiresAt: DateTime.now().add(const Duration(hours: 6)), refreshExpiresAt: DateTime.now().add(const Duration(days: 100)), createdAt: DateTime.now()));
  return GitHubReleases(GitHubApi(GitHubAuthManager(vault: vault, http: r, clientId: () async => 'CID'), r));
}

const repo = GitHubRepo(id: 1, owner: 'octo', name: 'site', isPrivate: true, defaultBranch: 'main', description: '', htmlUrl: '');

Map<String, dynamic> releaseJson(int id, String tag, {List<Object> assets = const []}) => {'id': id, 'tag_name': tag, 'name': tag, 'body': 'notes', 'draft': false, 'prerelease': false, 'created_at': '2026-12-10T10:00:00Z', 'html_url': 'https://github.com/octo/site/releases/tag/$tag', 'assets': assets};

void main() {
  group('pure helpers', () {
    test('content types', () {
      expect(guessContentType('app-release.apk'), 'application/vnd.android.package-archive');
      expect(guessContentType('Build.ZIP'), 'application/zip');
      expect(guessContentType('notes.txt'), 'text/plain');
      expect(guessContentType('thing.bin'), 'application/octet-stream');
    });

    test('tag names', () {
      for (final ok in ['v1.0.0', 'release-2026.12', 'v0.8.1-beta.1', 'a/b']) {
        expect(isValidTagName(ok), isTrue, reason: ok);
      }
      for (final bad in ['', 'has space', 'a..b', 'x~1', 'a:b', 'end/', '/start', 'x.lock', '-lead', 'a@{b', 'q?']) {
        expect(isValidTagName(bad), isFalse, reason: bad);
      }
    });
  });

  group('releases', () {
    test('list with assets', () async {
      final r = Router((m, p, q, b) => ok([releaseJson(1, 'v1', assets: [{'id': 5, 'name': 'app.apk', 'size': 100, 'download_count': 3}])]));
      final l = await (await svc(r)).list(repo);
      expect(l.single.tag, 'v1');
      expect(l.single.assets.single.name, 'app.apk');
      expect(l.single.assets.single.downloads, 3);
    });

    test('create: checks the tag is free, then sends tag, target, flags', () async {
      final r = Router((m, p, q, b) {
        if (m == 'GET') return err(404);
        return ok(releaseJson(9, 'v2'), 201);
      });
      final rel = await (await svc(r)).create(repo, tag: 'v2', target: 'main', body: 'notes', prerelease: true);
      expect(rel.id, 9);
      expect(r.log, ['GET /repos/octo/site/releases/tags/v2', 'POST /repos/octo/site/releases']);
    });

    test('create: a tag that already has a release is refused before anything is sent', () async {
      final r = Router((m, p, q, b) => ok(releaseJson(3, 'v2')));
      await expectLater((await svc(r)).create(repo, tag: 'v2', target: 'main'), throwsA(predicate((e) => e is GitHubApiException && e.message.contains('already exists'))));
      expect(r.log.where((l) => l.startsWith('POST')), isEmpty);
    });

    test('create: bad tag never reaches GitHub', () async {
      final r = Router((m, p, q, b) => err(500));
      await expectLater((await svc(r)).create(repo, tag: 'bad tag', target: 'main'), throwsA(isA<GitHubApiException>()));
      expect(r.log, isEmpty);
    });

    test('create: lost answer -> the release is looked up, not created twice', () async {
      var posts = 0;
      var gets = 0;
      final r = Router((m, p, q, b) {
        if (m == 'POST') {
          posts++;
          throw const GitHubNetworkException();
        }
        gets++;
        return gets == 1 ? err(404) : ok(releaseJson(11, 'v3'));
      });
      final rel = await (await svc(r)).create(repo, tag: 'v3', target: 'main');
      expect(rel.id, 11);
      expect(posts, 1);
    });
  });

  group('release files', () {
    test('upload goes to uploads.github.com with the right name and type', () async {
      final r = Router((m, p, q, b) => err(500), onUpload: (u, bytes) => ok({'id': 77, 'name': 'app.apk', 'size': 3}, 201));
      final rel = ReleaseInfo.fromJson(releaseJson(9, 'v2'))!;
      final a = await (await svc(r)).uploadAsset(repo, rel, 'app.apk', [1, 2, 3]);
      expect(a.id, 77);
      final u = r.uploads.single;
      expect(u.url.host, 'uploads.github.com');
      expect(u.url.path, '/repos/octo/site/releases/9/assets');
      expect(u.url.queryParameters, {'name': 'app.apk'});
      expect(u.contentType, 'application/vnd.android.package-archive');
      expect(u.bytes, [1, 2, 3]);
    });

    test('lost answer: it is accepted only if the same file really exists, never uploaded twice', () async {
      final rel = ReleaseInfo.fromJson(releaseJson(9, 'v2'))!;
      var ups = 0;
      final there = Router((m, p, q, b) => ok([{'id': 5, 'name': 'app.apk', 'size': 3, 'state': 'uploaded'}]), onUpload: (u, bytes) {
        ups++;
        throw const GitHubNetworkException();
      });
      expect((await (await svc(there)).uploadAsset(repo, rel, 'app.apk', [1, 2, 3])).id, 5);
      expect(ups, 1);
      final missing = Router((m, p, q, b) => ok([]), onUpload: (u, bytes) => throw const GitHubNetworkException());
      await expectLater((await svc(missing)).uploadAsset(repo, rel, 'app.apk', [1, 2, 3]), throwsA(isA<OutcomeUnknown>()));
    });

    test('same name twice: GitHub message is passed on; empty file refused', () async {
      final rel = ReleaseInfo.fromJson(releaseJson(9, 'v2'))!;
      final r = Router((m, p, q, b) => err(500), onUpload: (u, bytes) => err(422, 'already_exists'));
      await expectLater((await svc(r)).uploadAsset(repo, rel, 'a.apk', [1]), throwsA(isA<GitHubApiException>()));
      await expectLater((await svc(r)).uploadAsset(repo, rel, 'a.apk', []), throwsA(isA<GitHubApiException>()));
    });

    test('download asks for the file itself (octet-stream)', () async {
      final r = Router((m, p, q, b) => err(500), onDownload: (u, h) => const HttpBytes(200, [9, 8, 7], {}));
      expect(await (await svc(r)).downloadAsset(repo, 77), [9, 8, 7]);
      expect(r.log.single, 'DOWNLOAD /repos/octo/site/releases/assets/77');
      expect(r.downloadHeaders.single['Accept'], 'application/octet-stream');
    });

    test('uploads host is allowed, other hosts still are not', () async {
      expect(allowedGitHubHosts.contains('uploads.github.com'), isTrue);
      expect(allowedGitHubHosts.contains('evil.example.com'), isFalse);
      await expectLater(IoGitHubHttp().upload(Uri.parse('https://evil.example.com/x'), [1], contentType: 'text/plain'), throwsA(isA<ArgumentError>()));
    });

    test('deleting a release or a file needs the typed confirmation', () {
      expect(classifyOperation('DELETE', '/repos/octo/site/releases/9'), DangerLevel.confirm);
      expect(classifyOperation('DELETE', '/repos/octo/site/releases/assets/5'), DangerLevel.confirm);
    });
  });

  group('read-only information', () {
    test('deployments with their latest state; a missing status permission does not break the list', () async {
      final r = Router((m, p, q, b) {
        if (p.endsWith('/deployments')) {
          return ok([{'id': 1, 'environment': 'production', 'ref': 'main', 'sha': 'abc', 'created_at': '2026-12-10T10:00:00Z'}, {'id': 2, 'environment': 'staging', 'ref': 'dev', 'sha': 'def', 'created_at': '2026-12-09T10:00:00Z'}]);
        }
        if (p.contains('/deployments/1/statuses')) return ok([{'state': 'success'}]);
        return err(403, 'Resource not accessible by integration');
      });
      final d = await (await svc(r)).deployments(repo);
      expect(d.map((e) => e.environment), ['production', 'staging']);
      expect(d[0].state, 'success');
      expect(d[1].state, isNull);
    });

    test('environments and tags', () async {
      final r = Router((m, p, q, b) => p.endsWith('/environments') ? ok({'environments': [{'name': 'production'}, {'name': 'staging'}]}) : ok([{'name': 'v1'}, {'name': 'v2'}]));
      final s = await svc(r);
      expect(await s.environments(repo), ['production', 'staging']);
      expect(await s.tags(repo), ['v1', 'v2']);
    });
  });
}
