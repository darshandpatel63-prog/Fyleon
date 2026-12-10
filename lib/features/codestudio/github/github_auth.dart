import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

import '../../../core/security/secret_store.dart';
import 'github_http.dart';

/// What the user is asked to allow. Classic OAuth scopes (GitHub OAuth Apps do not offer finer ones).
/// Each preset says in plain words what it allows, BEFORE the user authorizes.
class GitHubAccess {
  const GitHubAccess(this.id, this.title, this.scopes, this.allows, this.neededFor);

  final String id;
  final String title;
  final List<String> scopes;
  final String allows;
  final String neededFor;

  String get scopeParam => scopes.join(' ');
}

const githubAccessPresets = <GitHubAccess>[
  GitHubAccess('identity', 'Only who I am', ['read:user'], 'Read your GitHub name and profile. Nothing else.', 'Checking that the connection works.'),
  GitHubAccess('public', 'Public repositories', ['public_repo'], 'Read and write your PUBLIC repositories (code, branches, releases, workflow runs).', 'Backup or Actions on public repositories.'),
  GitHubAccess('private', 'Public and private repositories', ['repo'], 'Read and write ALL your repositories, including private ones (code, branches, releases, Actions runs and logs, artifacts).', 'Backup or Actions on private repositories.'),
  GitHubAccess('private_workflow', 'Repositories and workflow files', ['repo', 'workflow'], 'Everything in the previous option, and also create/change files in .github/workflows/.', 'Editing GitHub workflow files from the editor.'),
];

GitHubAccess accessById(String id) => githubAccessPresets.firstWhere((a) => a.id == id, orElse: () => githubAccessPresets[1]);

/// Client ID of the OAuth App (not a secret) from config/github.json. '' = not set up yet.
Future<String> loadGitHubClientId() async {
  try {
    final j = jsonDecode(await rootBundle.loadString('config/github.json'));
    if (j is Map && j['clientId'] is String) return (j['clientId'] as String).trim();
  } catch (_) {}
  return '';
}

class DeviceCode {
  const DeviceCode({required this.deviceCode, required this.userCode, required this.verificationUri, required this.expiresIn, required this.interval});

  final String deviceCode;
  final String userCode;
  final String verificationUri;
  final int expiresIn;
  final int interval;
}

class GitHubAuthException implements Exception {
  const GitHubAuthException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// The token is not valid any more (expired, revoked, or the user removed the app on GitHub).
class GitHubTokenInvalid implements Exception {
  const GitHubTokenInvalid();
}

class GitHubUser {
  const GitHubUser(this.login, this.name, this.scopes);

  final String login;
  final String name;
  final List<String> scopes;
}

/// GitHub "device flow": the app shows a short code, the user types it on github.com, the app receives a token.
/// No password, no client secret and no browser redirect inside the app. [http] and [sleep] are injectable for tests.
class DeviceFlowClient {
  DeviceFlowClient(this.clientId, this.http, {Future<void> Function(Duration)? sleep}) : _sleep = sleep ?? ((d) => Future<void>.delayed(d));

  final String clientId;
  final GitHubHttp http;
  final Future<void> Function(Duration) _sleep;

  Future<DeviceCode> requestCode(List<String> scopes) async {
    if (clientId.isEmpty) throw const GitHubAuthException('GitHub is not set up yet (config/github.json has no Client ID).');
    final r = await http.post(Uri.parse('https://github.com/login/device/code'), {'client_id': clientId, 'scope': scopes.join(' ')});
    final j = r.json;
    if (r.status != 200 || j['device_code'] is! String) {
      final err = j['error'];
      if (err == 'device_flow_disabled') throw const GitHubAuthException('Turn on "Enable Device Flow" in the settings of your GitHub OAuth App.');
      throw const GitHubAuthException('GitHub did not give a code. Check the Client ID in config/github.json and your internet.');
    }
    return DeviceCode(
      deviceCode: j['device_code'] as String,
      userCode: '${j['user_code']}',
      verificationUri: '${j['verification_uri'] ?? 'https://github.com/login/device'}',
      expiresIn: (j['expires_in'] as num?)?.toInt() ?? 900,
      interval: (j['interval'] as num?)?.toInt() ?? 5,
    );
  }

  /// Asks GitHub once. Returns the token, or null while the user has not approved yet. Throws on denial / expiry.
  /// [slowDown] is set when GitHub asks to wait longer.
  Future<({String? token, bool slowDown})> pollOnce(String deviceCode) async {
    final r = await http.post(Uri.parse('https://github.com/login/oauth/access_token'), {
      'client_id': clientId,
      'device_code': deviceCode,
      'grant_type': 'urn:ietf:params:oauth:grant-type:device_code',
    });
    final j = r.json;
    final token = j['access_token'];
    if (token is String && token.isNotEmpty) return (token: token, slowDown: false);
    switch (j['error']) {
      case 'authorization_pending':
        return (token: null, slowDown: false);
      case 'slow_down':
        return (token: null, slowDown: true);
      case 'expired_token':
        throw const GitHubAuthException('The code expired. Start again.');
      case 'access_denied':
        throw const GitHubAuthException('You cancelled on GitHub. Nothing was connected.');
      default:
        throw const GitHubAuthException('GitHub refused the request. Start again.');
    }
  }

  /// Polls until approved, cancelled, denied or expired. Waits [DeviceCode.interval] seconds between asks (+5 on slow_down).
  Future<String> waitForToken(DeviceCode code, {bool Function()? cancelled}) async {
    var interval = code.interval < 1 ? 5 : code.interval;
    var waited = 0;
    while (waited <= code.expiresIn) {
      await _sleep(Duration(seconds: interval));
      waited += interval;
      if (cancelled?.call() ?? false) throw const GitHubAuthException('Cancelled.');
      final r = await pollOnce(code.deviceCode);
      if (r.token != null) return r.token!;
      if (r.slowDown) interval += 5;
    }
    throw const GitHubAuthException('The code expired. Start again.');
  }
}

/// Reads who the token belongs to. 401 = token invalid -> [GitHubTokenInvalid].
Future<GitHubUser> fetchGitHubUser(GitHubHttp http, String token) async {
  final r = await http.get(Uri.parse('https://api.github.com/user'), headers: {'Authorization': 'Bearer $token', 'X-GitHub-Api-Version': '2022-11-28'});
  if (r.status == 401) throw const GitHubTokenInvalid();
  if (r.status != 200 || r.json['login'] is! String) throw const GitHubAuthException('GitHub did not answer as expected. Try again later.');
  final scopes = (r.headers['x-oauth-scopes'] ?? '').split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
  return GitHubUser(r.json['login'] as String, '${r.json['name'] ?? ''}', scopes);
}

const githubTokenKey = 'github_token';

/// Saves the token ONLY in the secure store.
Future<void> saveGitHubToken(SecretStore store, String token) => store.write(githubTokenKey, token);

Future<String?> readGitHubToken(SecretStore store) => store.read(githubTokenKey);

Future<void> deleteGitHubToken(SecretStore store) => store.delete(githubTokenKey);
