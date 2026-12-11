import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

import 'github_credentials.dart';
import 'github_http.dart';

/// Public settings of the Fyleon GitHub App (config/github.json). Nothing here is secret.
class GitHubConfig {
  const GitHubConfig({this.clientId = '', this.appSlug = 'fyleon'});

  final String clientId;
  final String appSlug;

  bool get ready => clientId.isNotEmpty;

  /// Where the user installs the app on his account / chooses repositories.
  String get installUrl => 'https://github.com/apps/$appSlug/installations/new';
}

Future<GitHubConfig> loadGitHubConfig() async {
  try {
    final j = jsonDecode(await rootBundle.loadString('config/github.json'));
    if (j is Map) {
      final slug = (j['appSlug'] is String ? (j['appSlug'] as String).trim() : '');
      return GitHubConfig(clientId: j['clientId'] is String ? (j['clientId'] as String).trim() : '', appSlug: slug.isEmpty ? 'fyleon' : slug);
    }
  } catch (_) {}
  return const GitHubConfig();
}

Future<String> loadGitHubClientId() async => (await loadGitHubConfig()).clientId;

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

/// GitHub "device flow" for a GitHub App: the app shows a short code, the user types it on github.com, the app receives a
/// user access token (+ refresh token). No password, no client secret, no browser redirect (so NO callback URL is used).
/// [http] and [sleep] are injectable for tests.
class DeviceFlowClient {
  DeviceFlowClient(this.clientId, this.http, {Future<void> Function(Duration)? sleep}) : _sleep = sleep ?? ((d) => Future<void>.delayed(d));

  final String clientId;
  final GitHubHttp http;
  final Future<void> Function(Duration) _sleep;

  Future<DeviceCode> requestCode() async {
    if (clientId.isEmpty) throw const GitHubAuthException('GitHub is not set up yet (config/github.json has no Client ID).');
    // A GitHub App has its permissions fixed in its registration, so no "scope" is sent.
    final HttpResult r;
    try {
      r = await http.post(Uri.parse('https://github.com/login/device/code'), {'client_id': clientId});
    } on GitHubNetworkException {
      throw const GitHubAuthException('Could not reach GitHub. Check your internet and try again.');
    }
    final j = r.json;
    if (r.status != 200 || j['device_code'] is! String) {
      if (j['error'] == 'device_flow_disabled') throw const GitHubAuthException('Turn on "Enable Device Flow" in the settings of the Fyleon GitHub App.');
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

  /// Asks GitHub once. Returns the grant, or null while the user has not approved yet. Throws on denial / expiry.
  Future<({TokenGrant? grant, bool slowDown})> pollOnce(String deviceCode) async {
    final HttpResult r;
    try {
      r = await http.post(Uri.parse('https://github.com/login/oauth/access_token'), {
        'client_id': clientId,
        'device_code': deviceCode,
        'grant_type': 'urn:ietf:params:oauth:grant-type:device_code',
      });
    } on GitHubNetworkException {
      return (grant: null, slowDown: false); // a short network hiccup while waiting is not a failure; the next poll tries again
    }
    final grant = TokenGrant.fromJson(r.json);
    if (grant != null) return (grant: grant, slowDown: false);
    switch (r.json['error']) {
      case 'authorization_pending':
        return (grant: null, slowDown: false);
      case 'slow_down':
        return (grant: null, slowDown: true);
      case 'expired_token':
        throw const GitHubAuthException('The code expired. Start again.');
      case 'access_denied':
        throw const GitHubAuthException('You cancelled on GitHub. Nothing was connected.');
      default:
        throw const GitHubAuthException('GitHub refused the request. Start again.');
    }
  }

  /// Polls until approved, cancelled, denied or expired. Waits [DeviceCode.interval] seconds between asks (+5 on slow_down).
  Future<TokenGrant> waitForToken(DeviceCode code, {bool Function()? cancelled}) async {
    var interval = code.interval < 1 ? 5 : code.interval;
    var waited = 0;
    while (waited <= code.expiresIn) {
      await _sleep(Duration(seconds: interval));
      waited += interval;
      if (cancelled?.call() ?? false) throw const GitHubAuthException('Cancelled.');
      final r = await pollOnce(code.deviceCode);
      if (r.grant != null) return r.grant!;
      if (r.slowDown) interval += 5;
    }
    throw const GitHubAuthException('The code expired. Start again.');
  }
}
