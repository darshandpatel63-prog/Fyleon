import 'dart:convert';

import '../../../core/security/secret_store.dart';

/// What GitHub returns when a login or a refresh succeeds.
class TokenGrant {
  const TokenGrant({required this.accessToken, this.refreshToken, this.expiresInSeconds, this.refreshExpiresInSeconds, this.tokenType = 'bearer', this.scope = ''});

  final String accessToken;
  final String? refreshToken;
  final int? expiresInSeconds;
  final int? refreshExpiresInSeconds;
  final String tokenType;
  final String scope;

  static TokenGrant? fromJson(Map<String, dynamic> j) {
    final t = j['access_token'];
    if (t is! String || t.isEmpty) return null;
    final r = j['refresh_token'];
    return TokenGrant(
      accessToken: t,
      refreshToken: r is String && r.isNotEmpty ? r : null,
      expiresInSeconds: (j['expires_in'] as num?)?.toInt(),
      refreshExpiresInSeconds: (j['refresh_token_expires_in'] as num?)?.toInt(),
      tokenType: '${j['token_type'] ?? 'bearer'}',
      scope: '${j['scope'] ?? ''}',
    );
  }
}

/// The complete login of the user: access token + refresh token + their expiry times. It is ALWAYS saved and read as ONE
/// record, so a half-updated pair can never exist on the device.
class GitHubCredentials {
  const GitHubCredentials({required this.accessToken, this.refreshToken, this.accessExpiresAt, this.refreshExpiresAt, this.tokenType = 'bearer', this.scope = '', required this.createdAt});

  final String accessToken;
  final String? refreshToken;

  /// null = this token does not expire.
  final DateTime? accessExpiresAt;
  final DateTime? refreshExpiresAt;
  final String tokenType;
  final String scope;
  final DateTime createdAt;

  factory GitHubCredentials.fromGrant(TokenGrant g, DateTime now) => GitHubCredentials(
        accessToken: g.accessToken,
        refreshToken: g.refreshToken,
        accessExpiresAt: g.expiresInSeconds == null ? null : now.add(Duration(seconds: g.expiresInSeconds!)),
        refreshExpiresAt: g.refreshExpiresInSeconds == null ? null : now.add(Duration(seconds: g.refreshExpiresInSeconds!)),
        tokenType: g.tokenType,
        scope: g.scope,
        createdAt: now,
      );

  /// True when the access token expires within [margin] (or already expired).
  bool needsRefresh(DateTime now, {Duration margin = const Duration(minutes: 5)}) => accessExpiresAt != null && !now.isBefore(accessExpiresAt!.subtract(margin));

  bool accessExpired(DateTime now) => accessExpiresAt != null && !now.isBefore(accessExpiresAt!);

  bool canRefresh(DateTime now) => refreshToken != null && (refreshExpiresAt == null || now.isBefore(refreshExpiresAt!));

  String toJsonString() => jsonEncode({
        'v': 2,
        'access_token': accessToken,
        'refresh_token': refreshToken,
        'access_expires_at': accessExpiresAt?.toUtc().toIso8601String(),
        'refresh_expires_at': refreshExpiresAt?.toUtc().toIso8601String(),
        'token_type': tokenType,
        'scope': scope,
        'created_at': createdAt.toUtc().toIso8601String(),
      });

  static GitHubCredentials? tryParse(String raw) {
    try {
      final j = jsonDecode(raw);
      if (j is! Map || j['access_token'] is! String || (j['access_token'] as String).isEmpty) return null;
      DateTime? d(Object? v) => v is String ? DateTime.tryParse(v) : null;
      return GitHubCredentials(
        accessToken: j['access_token'] as String,
        refreshToken: j['refresh_token'] is String && (j['refresh_token'] as String).isNotEmpty ? j['refresh_token'] as String : null,
        accessExpiresAt: d(j['access_expires_at']),
        refreshExpiresAt: d(j['refresh_expires_at']),
        tokenType: '${j['token_type'] ?? 'bearer'}',
        scope: '${j['scope'] ?? ''}',
        createdAt: d(j['created_at']) ?? DateTime.now(),
      );
    } catch (_) {
      return null;
    }
  }
}

const githubCredentialsKey = 'github_credentials_v2';
const _legacyTokenKey = 'github_token'; // session 44 (OAuth App, one plain token)

/// The only place that reads and writes the GitHub login. Uses the secure store, one key, one write.
class CredentialVault {
  CredentialVault(this._store);

  final SecretStore _store;

  Future<GitHubCredentials?> load() async {
    final raw = await _store.read(githubCredentialsKey);
    if (raw != null) {
      final c = GitHubCredentials.tryParse(raw);
      if (c != null) return c;
      await _store.delete(githubCredentialsKey); // damaged record: remove, user connects again
      return null;
    }
    final legacy = await _store.read(_legacyTokenKey);
    if (legacy != null && legacy.isNotEmpty) return GitHubCredentials(accessToken: legacy, createdAt: DateTime.now());
    return null;
  }

  Future<void> save(GitHubCredentials c) async {
    await _store.write(githubCredentialsKey, c.toJsonString());
    await _store.delete(_legacyTokenKey);
  }

  Future<void> clear() async {
    await _store.delete(githubCredentialsKey);
    await _store.delete(_legacyTokenKey);
  }
}
