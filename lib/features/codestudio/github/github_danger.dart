/// Safety rules for GitHub operations. They live in the SERVICE layer (GitHubApi), not only in the screens, so no screen,
/// Forge workflow or Fyleon Action can skip them.

enum DangerLevel { safe, confirm, blocked }

class DangerConfirmation {
  const DangerConfirmation(this.typed);

  /// What the user typed in the confirmation box.
  final String typed;
}

List<String> _segments(String path) => path.split('?').first.split('/').where((s) => s.isNotEmpty).toList();

/// "owner/repo" when the path is under /repos/{owner}/{repo}, else null.
String? repoOfPath(String path) {
  final s = _segments(path);
  if (s.length >= 3 && s[0] == 'repos') return '${s[1]}/${s[2]}';
  return null;
}

/// Classifies a REST call.
///  - blocked: never done by Fyleon (repository deletion, ownership transfer, deleting an organization, app/token deletion)
///  - confirm: needs the user to TYPE a confirmation text first
///  - safe: everything else (screens still show a preview for writes)
DangerLevel classifyOperation(String method, String path, [Object? json]) {
  final m = method.toUpperCase();
  final s = _segments(path);
  if (s.isEmpty) return DangerLevel.safe;

  if (m == 'DELETE') {
    if (s[0] == 'repos' && s.length == 3) return DangerLevel.blocked; // delete a repository
    if (s[0] == 'orgs' && s.length == 2) return DangerLevel.blocked;
    if (s[0] == 'applications' || s[0] == 'app') return DangerLevel.blocked; // revoking tokens/apps is done on github.com
    if (s[0] == 'repos') return DangerLevel.confirm; // branches, tags, releases, files, comments, runs, collaborators ...
    return DangerLevel.confirm;
  }
  if (m == 'POST' && s[0] == 'repos' && s.length == 4 && s[3] == 'transfer') return DangerLevel.blocked;

  if (m == 'PATCH' && s[0] == 'repos' && s.length == 3 && json is Map) {
    const risky = {'name', 'private', 'visibility', 'archived', 'default_branch'};
    if (json.keys.any((k) => risky.contains(k))) return DangerLevel.confirm;
  }
  if (m == 'PUT' && s[0] == 'repos' && s.length >= 6 && s[3] == 'pulls' && s[5] == 'merge') return DangerLevel.confirm;
  if (m == 'PUT' && s[0] == 'repos' && s.length >= 5 && s[3] == 'collaborators') return DangerLevel.confirm;
  // Moving a branch pointer: normal commits are fast-forward (force false) = safe; a FORCE update can erase commits = typed confirmation.
  if (m == 'PATCH' && s[0] == 'repos' && s.length >= 3 && s.contains('git') && s.contains('refs') && json is Map && json['force'] == true) return DangerLevel.confirm;
  return DangerLevel.safe;
}

/// The text the user must type for a [DangerLevel.confirm] operation: the repository name ("owner/repo") when there is one.
String expectedConfirmation(String method, String path) => repoOfPath(path) ?? 'CONFIRM';

bool confirmationMatches(String method, String path, DangerConfirmation? c) => c != null && c.typed.trim() == expectedConfirmation(method, path);
