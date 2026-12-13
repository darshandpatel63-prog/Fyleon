import 'dart:async';

import '../../../core/security/secret_store.dart';
import 'github_auth_manager.dart';
import 'github_danger.dart';
import 'github_http.dart';

/// GitHub said no (HTTP status >= 400). [message] never contains a token.
class GitHubApiException implements Exception {
  const GitHubApiException(this.status, this.message, {this.requiredPermissions});

  final int status;
  final String message;

  /// From the X-Accepted-GitHub-Permissions header when GitHub tells which permission is missing.
  final String? requiredPermissions;

  bool get isPermissionDenied => status == 403 && (requiredPermissions != null || message.contains('not accessible by integration'));

  @override
  String toString() => message;
}

/// The request may or may not have been processed (timeout / connection lost / server error after sending).
/// It was NOT repeated, to avoid a duplicate commit, pull request or repository. Check the state first.
class OutcomeUnknown implements Exception {
  const OutcomeUnknown(this.method, this.path);

  final String method;
  final String path;

  @override
  String toString() => 'The connection was lost while sending this change to GitHub. It may or may not have been applied. Check on GitHub before trying again.';
}

class ConfirmationRequired implements Exception {
  const ConfirmationRequired(this.expectedText);

  final String expectedText;

  @override
  String toString() => 'Type "$expectedText" to confirm this change.';
}

class OperationBlocked implements Exception {
  const OperationBlocked(this.what);

  final String what;

  @override
  String toString() => 'Fyleon never does this ($what). Do it on github.com if you really want it.';
}

/// All calls to api.github.com go through here:
///  - valid token first (silent refresh), one retry after 401 (401 = not processed, so a retry cannot duplicate anything),
///  - NO blind retry of a change after a timeout or 5xx: [OutcomeUnknown] instead,
///  - dangerous operations are blocked or need a typed confirmation (see github_danger.dart),
///  - errors are redacted.
class GitHubApi {
  GitHubApi(this.auth, this.http);

  final GitHubAuthManager auth;
  final GitHubHttp http;

  static const _apiVersion = '2022-11-28';

  Future<HttpResult> request(String method, String path, {Map<String, String>? query, Object? json, DangerConfirmation? confirm}) async {
    final m = method.toUpperCase();
    switch (classifyOperation(m, path, json)) {
      case DangerLevel.blocked:
        throw OperationBlocked('$m $path');
      case DangerLevel.confirm:
        if (!confirmationMatches(m, path, confirm)) throw ConfirmationRequired(expectedConfirmation(m, path));
      case DangerLevel.safe:
        break;
    }
    final url = _url('api.github.com', path, query);
    final readOnly = m == 'GET' || m == 'HEAD';
    var token = await auth.validAccessToken();
    var refreshedOnce = false;
    var networkRetried = false;
    while (true) {
      HttpResult r;
      try {
        r = await http.send(m, url, headers: _headers(token), jsonBody: json);
      } on GitHubNetworkException {
        if (readOnly && !networkRetried) {
          networkRetried = true;
          continue;
        }
        if (readOnly) rethrow;
        throw OutcomeUnknown(m, path);
      }
      if (r.status == 401) {
        if (refreshedOnce) throw const ReauthRequired(ReauthReason.revoked);
        refreshedOnce = true;
        token = await auth.tokenAfterUnauthorized(token);
        continue;
      }
      if (r.status >= 500) {
        if (!readOnly) throw OutcomeUnknown(m, path);
        if (!networkRetried) {
          networkRetried = true;
          continue;
        }
      }
      if (r.status >= 400) throw _error(r, token);
      return r;
    }
  }

  /// Callers pass paths whose changing parts are ALREADY percent-encoded (file names, branch names, tags).
  /// `Uri.https(host, path)` would encode the "%" a second time ("my%20file" -> "my%2520file"), so the address is parsed instead.
  static Uri _url(String host, String path, Map<String, String>? query) {
    final base = Uri.parse('https://$host$path');
    return (query == null || query.isEmpty) ? base : base.replace(queryParameters: query);
  }

  Map<String, String> _headers(String token) => {
        'Authorization': 'Bearer $token',
        'Accept': 'application/vnd.github+json',
        'X-GitHub-Api-Version': _apiVersion,
      };

  GitHubApiException _error(HttpResult r, String token) {
    final raw = '${r.json['message'] ?? 'GitHub answered with an error (${r.status}).'}';
    return GitHubApiException(r.status, redactSecrets(raw, secrets: [token]), requiredPermissions: r.headers['x-accepted-github-permissions']);
  }

  Future<HttpResult> get(String path, {Map<String, String>? query}) => request('GET', path, query: query);

  /// Uploads raw bytes to uploads.github.com (release assets). 401 is retried once after a refresh (not processed);
  /// a lost connection is NEVER repeated: [OutcomeUnknown], the caller checks what exists.
  Future<HttpResult> upload(String path, List<int> bytes, {required String contentType, Map<String, String>? query}) async {
    final url = _url('uploads.github.com', path, query);
    var token = await auth.validAccessToken();
    var refreshed = false;
    while (true) {
      HttpResult r;
      try {
        r = await http.upload(url, bytes, contentType: contentType, headers: _headers(token));
      } on GitHubNetworkException {
        throw OutcomeUnknown('POST', path);
      }
      if (r.status == 401) {
        if (refreshed) throw const ReauthRequired(ReauthReason.revoked);
        refreshed = true;
        token = await auth.tokenAfterUnauthorized(token);
        continue;
      }
      if (r.status >= 500) throw OutcomeUnknown('POST', path);
      if (r.status >= 400) throw _error(r, token);
      return r;
    }
  }

  /// Raw bytes (workflow logs, artifacts). Same silent token renewal; a read, so one retry after a network problem.
  Future<List<int>> download(String path, {Map<String, String>? query, int maxBytes = 5 * 1024 * 1024, String? accept}) async {
    final url = _url('api.github.com', path, query);
    var token = await auth.validAccessToken();
    var refreshed = false;
    var retried = false;
    while (true) {
      HttpBytes r;
      try {
        r = await http.download(url, headers: {..._headers(token), if (accept != null) 'Accept': accept}, maxBytes: maxBytes);
      } on GitHubNetworkException {
        if (retried) rethrow;
        retried = true;
        continue;
      }
      if (r.status == 401) {
        if (refreshed) throw const ReauthRequired(ReauthReason.revoked);
        refreshed = true;
        token = await auth.tokenAfterUnauthorized(token);
        continue;
      }
      if (r.status == 404 || r.status == 410) throw GitHubApiException(r.status, 'This download is no longer available (GitHub keeps logs and artifacts only for a limited time).');
      if (r.status >= 400) throw GitHubApiException(r.status, 'GitHub refused the download (${r.status}).', requiredPermissions: r.headers['x-accepted-github-permissions']);
      return r.bytes;
    }
  }
}

// ------------------------------------------------------------------ account + installations

class GitHubUser {
  const GitHubUser(this.login, this.name);

  final String login;
  final String name;
}

/// One installation of the Fyleon GitHub App (on a person or an organization).
class GitHubInstallation {
  const GitHubInstallation({required this.id, required this.account, required this.accountType, required this.allRepositories, required this.permissions});

  final int id;
  final String account;
  final String accountType; // User | Organization
  final bool allRepositories; // false = "selected repositories"
  final Map<String, String> permissions; // e.g. {contents: write}

  /// Where the user changes which repositories the app may use.
  String get manageUrl => accountType == 'Organization' ? 'https://github.com/organizations/$account/settings/installations/$id' : 'https://github.com/settings/installations/$id';

  static GitHubInstallation? fromJson(Object? j) {
    if (j is! Map || j['id'] is! num) return null;
    final acc = j['account'];
    final perms = <String, String>{};
    final p = j['permissions'];
    if (p is Map) p.forEach((k, v) => perms['$k'] = '$v');
    return GitHubInstallation(
      id: (j['id'] as num).toInt(),
      account: acc is Map ? '${acc['login']}' : '',
      accountType: acc is Map ? '${acc['type'] ?? 'User'}' : 'User',
      allRepositories: j['repository_selection'] == 'all',
      permissions: perms,
    );
  }
}

Future<GitHubUser> fetchUser(GitHubApi api) async {
  final r = await api.get('/user');
  if (r.json['login'] is! String) throw const GitHubApiException(200, 'GitHub did not answer as expected. Try again later.');
  return GitHubUser(r.json['login'] as String, '${r.json['name'] ?? ''}');
}

Future<List<GitHubInstallation>> fetchInstallations(GitHubApi api) async {
  final r = await api.get('/user/installations', query: {'per_page': '100'});
  final list = r.json['installations'];
  if (list is! List) return const [];
  return list.map(GitHubInstallation.fromJson).whereType<GitHubInstallation>().toList();
}
