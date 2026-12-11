import 'dart:async';

import 'github_credentials.dart';
import 'github_http.dart';

/// Why the user has to connect again. This is the ONLY situation where a login prompt is shown.
enum ReauthReason { notConnected, refreshTokenExpired, revoked }

class ReauthRequired implements Exception {
  const ReauthRequired(this.reason);

  final ReauthReason reason;

  String get message => switch (reason) {
        ReauthReason.notConnected => 'GitHub is not connected.',
        ReauthReason.refreshTokenExpired => 'Your GitHub login was not used for about 6 months and has expired. Please connect again.',
        ReauthReason.revoked => 'GitHub says this login is no longer valid (it was revoked, or Fyleon was removed from your GitHub account). Please connect again.',
      };

  @override
  String toString() => message;
}

/// Refresh could not be done NOW (no internet, GitHub down). The login is kept; try again later.
class RefreshTemporarilyFailed implements Exception {
  const RefreshTemporarilyFailed();

  @override
  String toString() => 'Could not renew the GitHub login right now (no connection). It will be tried again.';
}

/// Keeps the GitHub login valid without bothering the user:
///  - refreshes the access token shortly BEFORE it expires (5 minutes margin),
///  - only ONE refresh runs at a time (single-flight); parallel requests wait for it,
///  - the refresh token is single-use: the new pair replaces the old one in ONE secure write,
///  - nothing runs in the background; it only works when a request needs a token.
class GitHubAuthManager {
  GitHubAuthManager({required this.vault, required this.http, required this.clientId, DateTime Function()? now, this.margin = const Duration(minutes: 5)}) : _now = now ?? DateTime.now;

  final CredentialVault vault;
  final GitHubHttp http;
  final Future<String> Function() clientId;
  final DateTime Function() _now;
  final Duration margin;

  Future<GitHubCredentials>? _inFlight;

  /// A new pair that GitHub already issued but that could not be written yet. It is retried before anything else,
  /// because the old refresh token is already dead.
  GitHubCredentials? _unsaved;

  Future<GitHubCredentials?> _current() async {
    final u = _unsaved;
    if (u != null) {
      try {
        await vault.save(u);
        _unsaved = null;
      } catch (_) {
        return u;
      }
    }
    return vault.load();
  }

  Future<bool> get isConnected async => (await _current()) != null;

  /// A token that is valid now. Refreshes first when it expires soon.
  Future<String> validAccessToken() async {
    final c = await _current();
    if (c == null) throw const ReauthRequired(ReauthReason.notConnected);
    if (!c.needsRefresh(_now(), margin: margin)) return c.accessToken;
    try {
      return (await _refresh(c.accessToken)).accessToken;
    } on RefreshTemporarilyFailed {
      if (!c.accessExpired(_now())) return c.accessToken; // still valid for a few minutes: keep working
      rethrow;
    }
  }

  /// Called after GitHub answered 401 for [rejected]. Returns a different, fresh token, or throws [ReauthRequired].
  Future<String> tokenAfterUnauthorized(String rejected) async {
    final c = await _current();
    if (c == null) throw const ReauthRequired(ReauthReason.notConnected);
    if (c.accessToken != rejected) return c.accessToken; // another request already refreshed it
    return (await _refresh(rejected)).accessToken;
  }

  Future<GitHubCredentials> _refresh(String basedOn) {
    final running = _inFlight;
    if (running != null) return running;
    final f = _doRefresh(basedOn).whenComplete(() => _inFlight = null);
    _inFlight = f;
    return f;
  }

  Future<GitHubCredentials> _doRefresh(String basedOn) async {
    final c = await _current();
    if (c == null) throw const ReauthRequired(ReauthReason.notConnected);
    if (c.accessToken != basedOn) return c; // somebody else was faster
    if (c.refreshToken == null) {
      await vault.clear();
      throw const ReauthRequired(ReauthReason.revoked);
    }
    if (!c.canRefresh(_now())) {
      await vault.clear();
      throw const ReauthRequired(ReauthReason.refreshTokenExpired);
    }
    final HttpResult r;
    try {
      r = await http.post(Uri.parse('https://github.com/login/oauth/access_token'), {
        'client_id': await clientId(),
        'grant_type': 'refresh_token',
        'refresh_token': c.refreshToken!,
      });
    } on GitHubNetworkException {
      throw const RefreshTemporarilyFailed();
    }
    if (r.status >= 500) throw const RefreshTemporarilyFailed();
    final grant = TokenGrant.fromJson(r.json);
    if (grant == null) {
      // GitHub answered 200 with an error: the refresh token is dead (used before, revoked, expired).
      final err = r.json['error'];
      if (err == 'bad_refresh_token' || err == 'unauthorized_client' || err == 'incorrect_client_credentials' || err == 'invalid_grant') {
        await vault.clear();
        throw const ReauthRequired(ReauthReason.revoked);
      }
      throw const RefreshTemporarilyFailed();
    }
    final fresh = GitHubCredentials.fromGrant(grant, _now());
    try {
      await vault.save(fresh); // ONE write: new access token + new refresh token + times
    } catch (_) {
      _unsaved = fresh; // keep it in memory and retry the write next time
    }
    return fresh;
  }
}
