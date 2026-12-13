import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyleon/core/security/secret_store.dart';
import 'package:fyleon/core/storage/prefs.dart';
import 'package:fyleon/features/codestudio/github/github_api.dart';
import 'package:fyleon/features/codestudio/github/github_auth.dart';
import 'package:fyleon/features/codestudio/github/github_auth_manager.dart';
import 'package:fyleon/features/codestudio/github/github_connection.dart';
import 'package:fyleon/features/codestudio/github/github_credentials.dart';
import 'package:fyleon/features/codestudio/github/github_danger.dart';
import 'package:fyleon/features/codestudio/github/github_http.dart';
import 'package:shared_preferences/shared_preferences.dart';

class Call {
  Call(this.method, this.url, this.form, this.headers, this.json);

  final String method;
  final Uri url;
  final Map<String, String>? form;
  final Map<String, String> headers;
  final Object? json;
}

/// Scripted GitHub. Each queued item is an HttpResult, an Exception to throw, or a Future<HttpResult> Function().
class FakeHttp implements GitHubHttp {
  FakeHttp(this.queue);

  final List<Object> queue;
  final List<Call> calls = [];

  Future<HttpResult> _next() async {
    if (queue.isEmpty) throw StateError('FakeHttp: no answer left');
    final a = queue.removeAt(0);
    if (a is Exception) throw a;
    if (a is Future<HttpResult> Function()) return a();
    return a as HttpResult;
  }

  @override
  Future<HttpResult> upload(Uri url, List<int> bytes, {required String contentType, Map<String, String> headers = const {}}) async => throw UnimplementedError();

  @override
  Future<HttpBytes> download(Uri url, {Map<String, String> headers = const {}, int maxBytes = 5 * 1024 * 1024}) async => throw UnimplementedError();

  @override
  Future<HttpResult> post(Uri url, Map<String, String> form) {
    calls.add(Call('POST', url, form, const {}, null));
    return _next();
  }

  @override
  Future<HttpResult> get(Uri url, {Map<String, String> headers = const {}}) {
    calls.add(Call('GET', url, null, headers, null));
    return _next();
  }

  @override
  Future<HttpResult> send(String method, Uri url, {Map<String, String> headers = const {}, Object? jsonBody}) {
    calls.add(Call(method, url, null, headers, jsonBody));
    return _next();
  }
}

HttpResult ok(Map<String, dynamic> j, {Map<String, String> h = const {}}) => HttpResult(200, j, h);
HttpResult status(int s, [Map<String, dynamic> j = const {}, Map<String, String> h = const {}]) => HttpResult(s, j, h);

const codeJson = {'device_code': 'DC', 'user_code': 'ABCD-1234', 'verification_uri': 'https://github.com/login/device', 'expires_in': 900, 'interval': 5};
const tokenA = 'ghu_aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
const refreshA = 'ghr_aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
const tokenB = 'ghu_bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
const refreshB = 'ghr_bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';

Map<String, dynamic> grantJson(String t, String r, {int exp = 28800}) => {'access_token': t, 'refresh_token': r, 'expires_in': exp, 'refresh_token_expires_in': 15897600, 'token_type': 'bearer', 'scope': ''};

/// A store that fails the next N writes (to test an interrupted save).
class FlakyStore extends MemorySecretStore {
  int failWrites = 0;

  @override
  Future<void> write(String key, String value) async {
    if (failWrites > 0) {
      failWrites--;
      throw Exception('disk error');
    }
    return super.write(key, value);
  }
}

void main() {
  final t0 = DateTime.utc(2026, 12, 10, 8);

  GitHubCredentials creds({String access = tokenA, String? refresh = refreshA, DateTime? exp, DateTime? refExp}) => GitHubCredentials(
        accessToken: access,
        refreshToken: refresh,
        accessExpiresAt: exp ?? t0.add(const Duration(hours: 8)),
        refreshExpiresAt: refExp ?? t0.add(const Duration(days: 180)),
        createdAt: t0,
      );

  Future<({GitHubAuthManager m, CredentialVault v, MemorySecretStore s, DateTime Function() clock, void Function(Duration) advance})> setup(FakeHttp http, {GitHubCredentials? c, MemorySecretStore? store}) async {
    final s = store ?? MemorySecretStore();
    final v = CredentialVault(s);
    if (c != null) await v.save(c);
    var now = t0;
    final m = GitHubAuthManager(vault: v, http: http, clientId: () async => 'CID', now: () => now);
    return (m: m, v: v, s: s, clock: () => now, advance: (Duration d) => now = now.add(d));
  }

  group('device flow', () {
    test('requests a code without scopes (permissions come from the GitHub App)', () async {
      final http = FakeHttp([ok(codeJson)]);
      final code = await DeviceFlowClient('CID', http).requestCode();
      expect(code.userCode, 'ABCD-1234');
      expect(http.calls.single.form, {'client_id': 'CID'});
      expect(http.calls.single.url.host, 'github.com');
    });

    test('clear messages for missing client id, disabled device flow and no internet', () async {
      await expectLater(DeviceFlowClient('', FakeHttp([])).requestCode(), throwsA(isA<GitHubAuthException>()));
      await expectLater(DeviceFlowClient('CID', FakeHttp([status(400, {'error': 'device_flow_disabled'})])).requestCode(), throwsA(predicate((e) => e is GitHubAuthException && e.message.contains('Device Flow'))));
      await expectLater(DeviceFlowClient('CID', FakeHttp([const GitHubNetworkException()])).requestCode(), throwsA(isA<GitHubAuthException>()));
    });

    test('poll results include the refresh token and expiry times', () async {
      final http = FakeHttp([ok({'error': 'authorization_pending'}), ok({'error': 'slow_down'}), ok(grantJson(tokenA, refreshA)), ok({'error': 'expired_token'}), ok({'error': 'access_denied'})]);
      final c = DeviceFlowClient('CID', http);
      expect((await c.pollOnce('DC')).grant, isNull);
      expect((await c.pollOnce('DC')).slowDown, isTrue);
      final g = (await c.pollOnce('DC')).grant!;
      expect(g.accessToken, tokenA);
      expect(g.refreshToken, refreshA);
      expect(g.expiresInSeconds, 28800);
      expect(g.refreshExpiresInSeconds, 15897600);
      await expectLater(c.pollOnce('DC'), throwsA(isA<GitHubAuthException>()));
      await expectLater(c.pollOnce('DC'), throwsA(isA<GitHubAuthException>()));
    });

    test('waits the interval, slows down by 5 s, survives a network hiccup', () async {
      final sleeps = <int>[];
      final http = FakeHttp([ok({'error': 'authorization_pending'}), const GitHubNetworkException(), ok({'error': 'slow_down'}), ok(grantJson(tokenA, refreshA))]);
      final c = DeviceFlowClient('CID', http, sleep: (d) async => sleeps.add(d.inSeconds));
      const code = DeviceCode(deviceCode: 'DC', userCode: 'X', verificationUri: 'u', expiresIn: 900, interval: 5);
      expect((await c.waitForToken(code)).accessToken, tokenA);
      expect(sleeps, [5, 5, 5, 10]);
    });

    test('stops when the code expires or the user cancels', () async {
      final http = FakeHttp(List.generate(10, (_) => ok({'error': 'authorization_pending'})));
      final c = DeviceFlowClient('CID', http, sleep: (_) async {});
      const short = DeviceCode(deviceCode: 'DC', userCode: 'X', verificationUri: 'u', expiresIn: 10, interval: 5);
      await expectLater(c.waitForToken(short), throwsA(isA<GitHubAuthException>()));
      var n = 0;
      await expectLater(c.waitForToken(const DeviceCode(deviceCode: 'DC', userCode: 'X', verificationUri: 'u', expiresIn: 900, interval: 5), cancelled: () => ++n > 1), throwsA(isA<GitHubAuthException>()));
    });
  });

  group('credential record', () {
    test('built from a grant, with expiry times', () {
      final c = GitHubCredentials.fromGrant(TokenGrant.fromJson(grantJson(tokenA, refreshA))!, t0);
      expect(c.accessExpiresAt, t0.add(const Duration(hours: 8)));
      expect(c.refreshExpiresAt, t0.add(const Duration(seconds: 15897600)));
      expect(c.needsRefresh(t0), isFalse);
      expect(c.needsRefresh(t0.add(const Duration(hours: 7, minutes: 56))), isTrue); // inside the 5 minute margin
      expect(c.accessExpired(t0.add(const Duration(hours: 8))), isTrue);
    });

    test('json round trip keeps everything', () {
      final back = GitHubCredentials.tryParse(creds().toJsonString())!;
      expect(back.accessToken, tokenA);
      expect(back.refreshToken, refreshA);
      expect(back.accessExpiresAt, creds().accessExpiresAt);
      expect(GitHubCredentials.tryParse('not json'), isNull);
      expect(GitHubCredentials.tryParse('{"access_token":""}'), isNull);
    });

    test('vault: one secure key, damaged record is removed, old single-token login is still read', () async {
      final s = MemorySecretStore();
      final v = CredentialVault(s);
      await v.save(creds());
      expect(s.data.keys, [githubCredentialsKey]);
      s.data[githubCredentialsKey] = '{broken';
      expect(await v.load(), isNull);
      expect(s.data.containsKey(githubCredentialsKey), isFalse);
      s.data['github_token'] = 'gho_legacylegacylegacylegacy';
      final legacy = (await v.load())!;
      expect(legacy.accessToken, 'gho_legacylegacylegacylegacy');
      expect(legacy.refreshToken, isNull);
      await v.save(creds());
      expect(s.data.containsKey('github_token'), isFalse);
    });
  });

  group('automatic renewal', () {
    test('a fresh token is used as it is (no network)', () async {
      final http = FakeHttp([]);
      final x = await setup(http, c: creds());
      expect(await x.m.validAccessToken(), tokenA);
      expect(http.calls, isEmpty);
    });

    test('refreshes shortly before expiry and rotates BOTH tokens in one record', () async {
      final http = FakeHttp([ok(grantJson(tokenB, refreshB))]);
      final x = await setup(http, c: creds());
      x.advance(const Duration(hours: 7, minutes: 57));
      expect(await x.m.validAccessToken(), tokenB);
      final f = http.calls.single.form!;
      expect(f['grant_type'], 'refresh_token');
      expect(f['refresh_token'], refreshA);
      expect(f['client_id'], 'CID');
      expect(f.containsKey('client_secret'), isFalse); // no secret exists in the app
      final saved = (await x.v.load())!;
      expect(saved.accessToken, tokenB);
      expect(saved.refreshToken, refreshB); // the old refresh token is gone
      expect(saved.accessExpiresAt, x.clock().add(const Duration(seconds: 28800)));
      expect(x.s.data.values.any((v) => v.contains(refreshA)), isFalse);
      // used again right away: no second refresh
      expect(await x.m.validAccessToken(), tokenB);
      expect(http.calls.length, 1);
    });

    test('simultaneous requests start ONE refresh', () async {
      final gate = Completer<HttpResult>();
      final http = FakeHttp([() => gate.future]);
      final x = await setup(http, c: creds());
      x.advance(const Duration(hours: 8, minutes: 1));
      final all = Future.wait([x.m.validAccessToken(), x.m.validAccessToken(), x.m.validAccessToken()]);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      gate.complete(ok(grantJson(tokenB, refreshB)));
      expect(await all, [tokenB, tokenB, tokenB]);
      expect(http.calls.length, 1);
    });

    test('after a 401: refresh once; if someone already refreshed, just use the new token', () async {
      final http = FakeHttp([ok(grantJson(tokenB, refreshB))]);
      final x = await setup(http, c: creds());
      expect(await x.m.tokenAfterUnauthorized(tokenA), tokenB);
      expect(await x.m.tokenAfterUnauthorized(tokenA), tokenB); // token A is old now: no new refresh
      expect(http.calls.length, 1);
    });

    test('no internet during refresh: login kept; still-valid token keeps working', () async {
      final http = FakeHttp([const GitHubNetworkException(), const GitHubNetworkException()]);
      final x = await setup(http, c: creds());
      x.advance(const Duration(hours: 7, minutes: 58));
      expect(await x.m.validAccessToken(), tokenA); // 2 minutes left: continue
      x.advance(const Duration(minutes: 5));
      await expectLater(x.m.validAccessToken(), throwsA(isA<RefreshTemporarilyFailed>()));
      expect((await x.v.load())!.refreshToken, refreshA); // nothing lost, tried again next time
    });

    test('server error during refresh is temporary, not a logout', () async {
      final x = await setup(FakeHttp([status(502)]), c: creds());
      x.advance(const Duration(hours: 9));
      await expectLater(x.m.validAccessToken(), throwsA(isA<RefreshTemporarilyFailed>()));
      expect(await x.v.load(), isNotNull);
    });

    test('revoked or already-used refresh token: login removed, clear reason', () async {
      final x = await setup(FakeHttp([ok({'error': 'bad_refresh_token'})]), c: creds());
      x.advance(const Duration(hours: 9));
      await expectLater(x.m.validAccessToken(), throwsA(predicate((e) => e is ReauthRequired && e.reason == ReauthReason.revoked)));
      expect(await x.v.load(), isNull);
    });

    test('expired refresh token: no network call, user must connect again', () async {
      final http = FakeHttp([]);
      final x = await setup(http, c: creds(refExp: t0.add(const Duration(days: 1))));
      x.advance(const Duration(days: 2));
      await expectLater(x.m.validAccessToken(), throwsA(predicate((e) => e is ReauthRequired && e.reason == ReauthReason.refreshTokenExpired)));
      expect(http.calls, isEmpty);
      expect(await x.v.load(), isNull);
    });

    test('a pair that could not be written is kept in memory and saved next time', () async {
      final store = FlakyStore();
      final http = FakeHttp([ok(grantJson(tokenB, refreshB))]);
      final x = await setup(http, c: creds(), store: store);
      x.advance(const Duration(hours: 9));
      store.failWrites = 1;
      expect(await x.m.validAccessToken(), tokenB); // GitHub already issued the new pair: it must not be lost
      expect((await x.m.validAccessToken()), tokenB); // retried the write, no second refresh
      expect((await x.v.load())!.refreshToken, refreshB);
      expect(http.calls.length, 1);
    });

    test('a token that never expires is never refreshed; a 401 then means it was revoked', () async {
      final http = FakeHttp([]);
      final x = await setup(http, c: GitHubCredentials(accessToken: 'gho_neverexpiresneverexpires', createdAt: t0));
      x.advance(const Duration(days: 400));
      expect(await x.m.validAccessToken(), 'gho_neverexpiresneverexpires');
      await expectLater(x.m.tokenAfterUnauthorized('gho_neverexpiresneverexpires'), throwsA(isA<ReauthRequired>()));
      expect(http.calls, isEmpty);
    });
  });

  group('GitHubApi', () {
    Future<({GitHubApi api, FakeHttp http, CredentialVault v, void Function(Duration) advance})> make(List<Object> api, {List<Object> auth = const []}) async {
      // One fake for both: refresh calls (post) and API calls (send) are answered in call order.
      final http = FakeHttp([...api]);
      final x = await setup(http, c: creds());
      return (api: GitHubApi(x.m, http), http: http, v: x.v, advance: x.advance);
    }

    test('sends the token and the API version', () async {
      final x = await make([ok({'login': 'octo'})]);
      await x.api.get('/user');
      final c = x.http.calls.single;
      expect(c.url.host, 'api.github.com');
      expect(c.headers['Authorization'], 'Bearer $tokenA');
      expect(c.headers['X-GitHub-Api-Version'], '2022-11-28');
    });

    test('401 -> silent refresh -> the same request is repeated once with the new token (even a change)', () async {
      final x = await make([status(401), ok(grantJson(tokenB, refreshB)), status(201, {'number': 7})]);
      final r = await x.api.request('POST', '/repos/o/r/pulls', json: {'title': 't'});
      expect(r.status, 201);
      expect(x.http.calls.map((c) => c.method), ['POST', 'POST', 'POST']);
      expect(x.http.calls[0].headers['Authorization'], 'Bearer $tokenA');
      expect(x.http.calls[2].headers['Authorization'], 'Bearer $tokenB');
    });

    test('a second 401 means connect again', () async {
      final x = await make([status(401), ok(grantJson(tokenB, refreshB)), status(401)]);
      await expectLater(x.api.get('/user'), throwsA(isA<ReauthRequired>()));
    });

    test('a change is NEVER repeated after a timeout or server error (no duplicate PR / commit / repo)', () async {
      final a = await make([const GitHubNetworkException()]);
      await expectLater(a.api.request('POST', '/user/repos', json: {'name': 'x'}), throwsA(isA<OutcomeUnknown>()));
      expect(a.http.calls.length, 1);
      final b = await make([status(502)]);
      await expectLater(b.api.request('PUT', '/repos/o/r/contents/a.txt', json: {'message': 'm', 'content': 'QQ=='}), throwsA(isA<OutcomeUnknown>()));
      expect(b.http.calls.length, 1);
    });

    test('reading is retried once after a network problem', () async {
      final x = await make([const GitHubNetworkException(), ok({'login': 'octo'})]);
      expect((await x.api.get('/user')).json['login'], 'octo');
      expect(x.http.calls.length, 2);
    });

    test('permission denied tells which permission is missing', () async {
      final x = await make([status(403, {'message': 'Resource not accessible by integration'}, {'x-accepted-github-permissions': 'administration=write'})]);
      try {
        await x.api.request('POST', '/user/repos', json: {'name': 'x'});
        fail('should throw');
      } on GitHubApiException catch (e) {
        expect(e.isPermissionDenied, isTrue);
        expect(e.requiredPermissions, 'administration=write');
      }
    });

    test('errors never contain the token', () async {
      final x = await make([status(422, {'message': 'bad $tokenA value'})]);
      try {
        await x.api.get('/user');
        fail('should throw');
      } on GitHubApiException catch (e) {
        expect(e.message.contains(tokenA), isFalse);
      }
    });

    test('two API calls at the same moment near expiry share one refresh', () async {
      final gate = Completer<HttpResult>();
      final x = await make([() => gate.future, ok({'a': 1}), ok({'b': 2})]);
      x.advance(const Duration(hours: 8, minutes: 1));
      final both = Future.wait([x.api.get('/user'), x.api.get('/user/installations')]);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      gate.complete(ok(grantJson(tokenB, refreshB)));
      await both;
      expect(x.http.calls.where((c) => c.url.host == 'github.com').length, 1);
      expect(x.http.calls.where((c) => c.url.host == 'api.github.com').every((c) => c.headers['Authorization'] == 'Bearer $tokenB'), isTrue);
    });
  });

  group('dangerous operations (service layer)', () {
    test('classification', () {
      expect(classifyOperation('DELETE', '/repos/o/r'), DangerLevel.blocked);
      expect(classifyOperation('POST', '/repos/o/r/transfer'), DangerLevel.blocked);
      expect(classifyOperation('DELETE', '/orgs/acme'), DangerLevel.blocked);
      expect(classifyOperation('DELETE', '/repos/o/r/git/refs/heads/x'), DangerLevel.confirm);
      expect(classifyOperation('DELETE', '/repos/o/r/releases/5'), DangerLevel.confirm);
      expect(classifyOperation('PATCH', '/repos/o/r', {'name': 'new'}), DangerLevel.confirm);
      expect(classifyOperation('PATCH', '/repos/o/r', {'private': true}), DangerLevel.confirm);
      expect(classifyOperation('PATCH', '/repos/o/r', {'description': 'hi'}), DangerLevel.safe);
      expect(classifyOperation('PUT', '/repos/o/r/pulls/3/merge'), DangerLevel.confirm);
      expect(classifyOperation('POST', '/user/repos', {'name': 'x'}), DangerLevel.safe);
      expect(classifyOperation('GET', '/repos/o/r'), DangerLevel.safe);
    });

    test('repository deletion never reaches the network, whatever the caller does', () async {
      final http = FakeHttp([]);
      final x = await setup(http, c: creds());
      final api = GitHubApi(x.m, http);
      await expectLater(api.request('DELETE', '/repos/o/r', confirm: const DangerConfirmation('o/r')), throwsA(isA<OperationBlocked>()));
      await expectLater(api.request('POST', '/repos/o/r/transfer', json: {'new_owner': 'x'}, confirm: const DangerConfirmation('o/r')), throwsA(isA<OperationBlocked>()));
      expect(http.calls, isEmpty);
    });

    test('typed confirmation is required and must match the repository', () async {
      final http = FakeHttp([status(204)]);
      final x = await setup(http, c: creds());
      final api = GitHubApi(x.m, http);
      await expectLater(api.request('DELETE', '/repos/o/r/git/refs/heads/x'), throwsA(predicate((e) => e is ConfirmationRequired && e.expectedText == 'o/r')));
      await expectLater(api.request('DELETE', '/repos/o/r/git/refs/heads/x', confirm: const DangerConfirmation('wrong')), throwsA(isA<ConfirmationRequired>()));
      expect(http.calls, isEmpty);
      final r = await api.request('DELETE', '/repos/o/r/git/refs/heads/x', confirm: const DangerConfirmation('o/r'));
      expect(r.status, 204);
    });
  });

  group('installations', () {
    test('parse "all" and "selected" with permissions and the manage link', () async {
      final http = FakeHttp([
        ok({
          'total_count': 2,
          'installations': [
            {'id': 11, 'account': {'login': 'octo', 'type': 'User'}, 'repository_selection': 'all', 'permissions': {'contents': 'write', 'metadata': 'read'}},
            {'id': 12, 'account': {'login': 'acme', 'type': 'Organization'}, 'repository_selection': 'selected', 'permissions': {'issues': 'write'}},
          ],
        }),
      ]);
      final x = await setup(http, c: creds());
      final list = await fetchInstallations(GitHubApi(x.m, http));
      expect(list.length, 2);
      expect(list[0].allRepositories, isTrue);
      expect(list[0].manageUrl, 'https://github.com/settings/installations/11');
      expect(list[1].allRepositories, isFalse);
      expect(list[1].manageUrl, 'https://github.com/organizations/acme/settings/installations/12');
      expect(list[1].permissions['issues'], 'write');
    });
  });

  group('safety', () {
    test('only github hosts over https', () async {
      final h = IoGitHubHttp();
      await expectLater(h.get(Uri.parse('https://evil.example.com/x')), throwsA(isA<ArgumentError>()));
      await expectLater(h.get(Uri.parse('http://api.github.com/user')), throwsA(isA<ArgumentError>()));
      await expectLater(h.send('POST', Uri.parse('https://evil.example.com/x'), jsonBody: {'a': 1}), throwsA(isA<ArgumentError>()));
    });

    test('tokens are removed from texts', () {
      expect(redactSecrets('failed with $tokenA here'), 'failed with *** here');
      expect(redactSecrets('r $refreshA x'), 'r *** x');
      expect(redactSecrets('x github_pat_${'a' * 30} y'), 'x *** y');
      expect(redactSecrets('secret-value-123 leaked', secrets: ['secret-value-123']), '*** leaked');
    });
  });

  group('connection state', () {
    Future<ProviderContainer> makeContainer(FakeHttp http, MemorySecretStore store, {Map<String, Object> prefs = const {}, String clientId = 'CID'}) async {
      SharedPreferences.setMockInitialValues(prefs);
      final sp = await SharedPreferences.getInstance();
      final c = ProviderContainer(overrides: [
        sharedPrefsProvider.overrideWithValue(sp),
        secretStoreProvider.overrideWithValue(store),
        githubHttpProvider.overrideWithValue(http),
        githubConfigLoaderProvider.overrideWithValue(() async => GitHubConfig(clientId: clientId, appSlug: 'fyleon')),
        deviceFlowFactoryProvider.overrideWithValue((id) => DeviceFlowClient(id, http, sleep: (_) async {})),
      ]);
      addTearDown(c.dispose);
      return c;
    }

    test('connect: credentials only in the secure store (one record), prefs only hold the login name', () async {
      final store = MemorySecretStore();
      final http = FakeHttp([
        ok(codeJson),
        ok(grantJson(tokenA, refreshA)),
        ok({'login': 'octo', 'name': 'Octo'}),
        ok({'installations': []}),
      ]);
      final c = await makeContainer(http, store);
      await c.read(githubConnectionProvider.notifier).connect();
      final s = c.read(githubConnectionProvider);
      expect(s.status, GitHubStatus.connected);
      expect(s.login, 'octo');
      expect(s.installations, isEmpty);
      expect(s.message, contains('install'));
      expect(store.data.keys, [githubCredentialsKey]);
      final prefs = await SharedPreferences.getInstance();
      for (final k in prefs.getKeys()) {
        final v = '${prefs.get(k)}';
        expect(v.contains(tokenA) || v.contains(refreshA), isFalse, reason: k);
      }
    });

    test('after an app restart the account is shown without any network call', () async {
      final c = await makeContainer(FakeHttp([]), MemorySecretStore(), prefs: {'github_login': 'octo'});
      expect(c.read(githubConnectionProvider).status, GitHubStatus.connected);
    });

    test('a revoked login is detected: credentials removed, "connect again" with the reason', () async {
      final store = MemorySecretStore();
      final http = FakeHttp([status(401), ok({'error': 'bad_refresh_token'})]);
      final c = await makeContainer(http, store, prefs: {'github_login': 'octo'});
      await CredentialVault(store).save(GitHubCredentials(accessToken: tokenA, refreshToken: refreshA, accessExpiresAt: DateTime.now().add(const Duration(hours: 5)), refreshExpiresAt: DateTime.now().add(const Duration(days: 100)), createdAt: DateTime.now()));
      await c.read(githubConnectionProvider.notifier).verify();
      final s = c.read(githubConnectionProvider);
      expect(s.status, GitHubStatus.needsReconnect);
      expect(s.message, contains('no longer valid'));
      expect(store.data, isEmpty);
    });

    test('disconnect removes credentials and the login name', () async {
      final store = MemorySecretStore();
      final c = await makeContainer(FakeHttp([]), store, prefs: {'github_login': 'octo'});
      await CredentialVault(store).save(creds());
      await c.read(githubConnectionProvider.notifier).disconnect();
      expect(c.read(githubConnectionProvider).status, GitHubStatus.disconnected);
      expect(store.data, isEmpty);
      expect((await SharedPreferences.getInstance()).getString('github_login'), isNull);
    });

    test('a denied login ends as disconnected with a plain message', () async {
      final http = FakeHttp([ok(codeJson), ok({'error': 'access_denied'})]);
      final c = await makeContainer(http, MemorySecretStore());
      await c.read(githubConnectionProvider.notifier).connect();
      final s = c.read(githubConnectionProvider);
      expect(s.status, GitHubStatus.disconnected);
      expect(s.message, contains('cancelled'));
    });
  });

  group('repository hygiene', () {
    final tokenRe = RegExp(r'\b(?:gh[pousr]_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{30,})\b');

    test('config/github.json holds only public values', () {
      final j = jsonDecode(File('config/github.json').readAsStringSync()) as Map<String, dynamic>;
      expect(j.keys.toSet().difference({'_readme', 'clientId', 'appSlug'}), isEmpty);
      final id = j['clientId'] as String;
      expect(id.isEmpty || id.startsWith('Iv'), isTrue, reason: 'a GitHub App Client ID starts with Iv');
    });

    test('no token-looking text in source, config, workflows or docs', () {
      final roots = ['lib', 'config', '.github', 'docs', 'tool'];
      for (final r in roots) {
        if (!Directory(r).existsSync()) continue;
        for (final f in Directory(r).listSync(recursive: true).whereType<File>()) {
          if (!RegExp(r'\.(dart|json|yml|yaml|md|py|sh|txt)$').hasMatch(f.path)) continue;
          expect(tokenRe.hasMatch(f.readAsStringSync()), isFalse, reason: f.path);
        }
      }
    });

    test('workflows read secrets only through the secrets context', () {
      for (final f in Directory('.github/workflows').listSync().whereType<File>()) {
        final text = f.readAsStringSync();
        expect(RegExp(r'(password|token|secret)\s*[:=]\s*["\x27]?[A-Za-z0-9+/=_\-]{24,}', caseSensitive: false).hasMatch(text.replaceAll(RegExp(r'\$\{\{[^}]*\}\}'), '')), isFalse, reason: f.path);
      }
    });

    test('secret-bearing files are git-ignored', () {
      final ignore = File('.gitignore').readAsStringSync();
      for (final p in ['*.jks', '*.keystore', '.env', '*.pem', '*.p12']) {
        expect(ignore.contains(p), isTrue, reason: p);
      }
    });
  });
}
