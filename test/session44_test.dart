import 'package:flutter_test/flutter_test.dart';
import 'package:fyleon/core/security/secret_store.dart';
import 'package:fyleon/core/storage/prefs.dart';
import 'package:fyleon/features/codestudio/github/github_auth.dart';
import 'package:fyleon/features/codestudio/github/github_connection.dart';
import 'package:fyleon/features/codestudio/github/github_http.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Scripted GitHub: answers are taken from the queue in order.
class FakeHttp implements GitHubHttp {
  FakeHttp(this.answers);

  final List<HttpResult> answers;
  final List<Uri> calls = [];
  final List<Map<String, String>> forms = [];

  HttpResult _next(Uri u) {
    calls.add(u);
    return answers.removeAt(0);
  }

  @override
  Future<HttpResult> post(Uri url, Map<String, String> form) async {
    forms.add(form);
    return _next(url);
  }

  @override
  Future<HttpResult> get(Uri url, {Map<String, String> headers = const {}}) async => _next(url);
}

HttpResult ok(Map<String, dynamic> j, {Map<String, String> h = const {}}) => HttpResult(200, j, h);

const codeJson = {'device_code': 'DC', 'user_code': 'ABCD-1234', 'verification_uri': 'https://github.com/login/device', 'expires_in': 900, 'interval': 5};
const fakeToken = 'gho_abcdefghijklmnopqrstuvwxyz0123456789';

void main() {
  group('device flow', () {
    test('requests a code with the chosen scopes', () async {
      final http = FakeHttp([ok(codeJson)]);
      final code = await DeviceFlowClient('CID', http).requestCode(['repo', 'workflow']);
      expect(code.userCode, 'ABCD-1234');
      expect(http.forms.single['scope'], 'repo workflow');
      expect(http.forms.single['client_id'], 'CID');
      expect(http.calls.single.host, 'github.com');
    });

    test('clear messages for missing client id and disabled device flow', () async {
      await expectLater(DeviceFlowClient('', FakeHttp([])).requestCode(['repo']), throwsA(isA<GitHubAuthException>()));
      final http = FakeHttp([const HttpResult(400, {'error': 'device_flow_disabled'}, {})]);
      await expectLater(DeviceFlowClient('CID', http).requestCode(['repo']), throwsA(predicate((e) => e is GitHubAuthException && e.message.contains('Device Flow'))));
    });

    test('poll results', () async {
      final http = FakeHttp([
        ok({'error': 'authorization_pending'}),
        ok({'error': 'slow_down'}),
        ok({'access_token': fakeToken}),
        ok({'error': 'expired_token'}),
        ok({'error': 'access_denied'}),
      ]);
      final c = DeviceFlowClient('CID', http);
      expect((await c.pollOnce('DC')).token, isNull);
      expect((await c.pollOnce('DC')).slowDown, isTrue);
      expect((await c.pollOnce('DC')).token, fakeToken);
      await expectLater(c.pollOnce('DC'), throwsA(isA<GitHubAuthException>()));
      await expectLater(c.pollOnce('DC'), throwsA(isA<GitHubAuthException>()));
    });

    test('waits the interval, slows down by 5 s, returns the token', () async {
      final sleeps = <int>[];
      final http = FakeHttp([ok({'error': 'authorization_pending'}), ok({'error': 'slow_down'}), ok({'access_token': fakeToken})]);
      final c = DeviceFlowClient('CID', http, sleep: (d) async => sleeps.add(d.inSeconds));
      const code = DeviceCode(deviceCode: 'DC', userCode: 'X', verificationUri: 'u', expiresIn: 900, interval: 5);
      expect(await c.waitForToken(code), fakeToken);
      expect(sleeps, [5, 5, 10]);
    });

    test('stops when the code expires or the user cancels', () async {
      final http = FakeHttp(List.generate(10, (_) => ok({'error': 'authorization_pending'})));
      final c = DeviceFlowClient('CID', http, sleep: (_) async {});
      const short = DeviceCode(deviceCode: 'DC', userCode: 'X', verificationUri: 'u', expiresIn: 10, interval: 5);
      await expectLater(c.waitForToken(short), throwsA(isA<GitHubAuthException>()));
      var calls = 0;
      await expectLater(c.waitForToken(const DeviceCode(deviceCode: 'DC', userCode: 'X', verificationUri: 'u', expiresIn: 900, interval: 5), cancelled: () => ++calls > 1), throwsA(isA<GitHubAuthException>()));
    });
  });

  group('user and token checks', () {
    test('reads login and scopes', () async {
      final http = FakeHttp([ok({'login': 'octo', 'name': 'Octo Cat'}, h: {'x-oauth-scopes': 'repo, workflow'})]);
      final u = await fetchGitHubUser(http, fakeToken);
      expect(u.login, 'octo');
      expect(u.scopes, ['repo', 'workflow']);
      expect(http.calls.single.host, 'api.github.com');
    });

    test('401 = token invalid, other errors are plain messages', () async {
      await expectLater(fetchGitHubUser(FakeHttp([const HttpResult(401, {}, {})]), fakeToken), throwsA(isA<GitHubTokenInvalid>()));
      await expectLater(fetchGitHubUser(FakeHttp([const HttpResult(500, {}, {})]), fakeToken), throwsA(isA<GitHubAuthException>()));
    });
  });

  group('safety', () {
    test('only github hosts over https', () async {
      final h = IoGitHubHttp();
      await expectLater(h.get(Uri.parse('https://evil.example.com/x')), throwsA(isA<ArgumentError>()));
      await expectLater(h.get(Uri.parse('http://api.github.com/user')), throwsA(isA<ArgumentError>()));
    });

    test('tokens are removed from texts', () {
      expect(redactSecrets('failed with $fakeToken here'), 'failed with *** here');
      expect(redactSecrets('x ghp_${'a' * 30} y'), 'x *** y');
      expect(redactSecrets('secret-value-123 leaked', secrets: ['secret-value-123']), '*** leaked');
    });

    test('permission presets explain themselves and are least-privilege ordered', () {
      for (final a in githubAccessPresets) {
        expect(a.allows, isNotEmpty);
        expect(a.neededFor, isNotEmpty);
      }
      expect(accessById('identity').scopes, ['read:user']);
      expect(accessById('public').scopes, ['public_repo']);
      expect(accessById('private_workflow').scopeParam, 'repo workflow');
      expect(accessById('unknown').id, 'private');
    });
  });

  group('connection state', () {
    Future<ProviderContainer> make(FakeHttp http, MemorySecretStore store, {Map<String, Object> prefs = const {}}) async {
      SharedPreferences.setMockInitialValues(prefs);
      final sp = await SharedPreferences.getInstance();
      final c = ProviderContainer(overrides: [
        sharedPrefsProvider.overrideWithValue(sp),
        secretStoreProvider.overrideWithValue(store),
        githubHttpProvider.overrideWithValue(http),
        githubClientIdLoaderProvider.overrideWithValue(() async => 'CID'),
        deviceFlowFactoryProvider.overrideWithValue((id) => DeviceFlowClient(id, http, sleep: (_) async {})),
      ]);
      addTearDown(c.dispose);
      return c;
    }

    test('connect saves the token only in the secure store', () async {
      final store = MemorySecretStore();
      final http = FakeHttp([ok(codeJson), ok({'access_token': fakeToken}), ok({'login': 'octo'}, h: {'x-oauth-scopes': 'repo'})]);
      final c = await make(http, store);
      await c.read(githubConnectionProvider.notifier).connect(accessById('private'));
      final s = c.read(githubConnectionProvider);
      expect(s.status, GitHubStatus.connected);
      expect(s.login, 'octo');
      expect(store.data[githubTokenKey], fakeToken);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getKeys().any((k) => (prefs.get(k) ?? '').toString().contains(fakeToken)), isFalse);
    });

    test('a revoked token is detected and removed', () async {
      final store = MemorySecretStore()..data[githubTokenKey] = fakeToken;
      final http = FakeHttp([const HttpResult(401, {}, {})]);
      final c = await make(http, store, prefs: {'github_login': 'octo'});
      expect(c.read(githubConnectionProvider).status, GitHubStatus.connected); // local data only, no network yet
      await c.read(githubConnectionProvider.notifier).verify();
      expect(c.read(githubConnectionProvider).status, GitHubStatus.expired);
      expect(store.data.containsKey(githubTokenKey), isFalse);
    });

    test('disconnect removes token and login', () async {
      final store = MemorySecretStore()..data[githubTokenKey] = fakeToken;
      final c = await make(FakeHttp([]), store, prefs: {'github_login': 'octo'});
      await c.read(githubConnectionProvider.notifier).disconnect();
      expect(c.read(githubConnectionProvider).status, GitHubStatus.disconnected);
      expect(store.data, isEmpty);
      expect((await SharedPreferences.getInstance()).getString('github_login'), isNull);
    });

    test('a denied login ends as disconnected with a plain message', () async {
      final http = FakeHttp([ok(codeJson), ok({'error': 'access_denied'})]);
      final c = await make(http, MemorySecretStore());
      await c.read(githubConnectionProvider.notifier).connect(accessById('public'));
      final s = c.read(githubConnectionProvider);
      expect(s.status, GitHubStatus.disconnected);
      expect(s.message, contains('cancelled'));
    });
  });
}
